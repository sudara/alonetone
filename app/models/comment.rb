class Comment < ActiveRecord::Base
  include SoftDeletion

  BANNED_WORDS = %w[
    pussy porn onlyfans terpene movies http erotic gay girls adult chicks tits asian milf sex casino
    softcore hardcore credit repayment anal masturbate slut fetish nude viagra blowjob bondage
  ].freeze

  scope :recent,             -> { order('comments.id DESC') }
  scope :only_public,        -> { recent.where(is_spam: false).where(private: false) }
  scope :by_member,          -> { recent.where('commenter_id IS NOT NULL') }
  scope :include_private,    -> { recent.where(is_spam: false) }
  scope :public_or_private,  ->(has_access) { has_access ? include_private : only_public }
  scope :spam,               -> { with_deleted.recent.where(is_spam: true) }
  scope :on_track,           -> { where(commentable_type: 'Asset') }
  scope :last_5_private,     -> { on_track.include_private.limit(5) }
  scope :last_5_public,      -> { on_track.only_public.limit(5) }
  scope :made_between,       ->(start, finish) { where('comments.created_at BETWEEN ? AND ?', start, finish) }
  scope :to_other_members,   -> { joins(:user).where("users.current_login_ip != remote_ip").where("commenter_id != user_id") }

  def self.filter_by(filter)
    case filter
    when 'is_spam' then with_deleted.where(is_spam: true).recent
    else recent
    end
  end

  # Every part uses its own index. With an OR, MySQL would read the whole table.
  def self.search(query)
    query = query.strip
    commenter = "#{sanitize_sql_like(query.delete_prefix('@'))}%"
    matches = [
      where('MATCH(comments.body) AGAINST (? IN BOOLEAN MODE)', fulltext_query(query)),
      where(commenter_id: User.with_deleted.where('login LIKE :q OR email LIKE :q', q: commenter).select(:id)),
      where(remote_ip: query)
    ]
    live_or_spam = with_deleted.where(deleted_at: nil).or(with_deleted.where(is_spam: true))

    live_or_spam.with(matches: matches.map { |match| match.with_deleted.select(:id) })
      .where('comments.id IN (SELECT id FROM matches)').recent
  end

  # one word matches as the start of a word, several words match as a phrase
  def self.fulltext_query(query)
    query.match?(/\A[[:alnum:]_]+\z/) ? "#{query}*" : %("#{query.delete('"')}")
  end
  private_class_method :fulltext_query

  DISPLAY_ASSOCIATIONS = {
    commenter: [:profile, { avatar_image_attachment: :blob }],
    commentable: { user: [:profile, :settings, { avatar_image_attachment: :blob }] }
  }.freeze

  def self.with_preloads
    includes(DISPLAY_ASSOCIATIONS)
  end

  def self.preload_for_display(comments)
    ActiveRecord::Associations::Preloader.new(records: comments, associations: DISPLAY_ASSOCIATIONS).call
  end

  # For the comments of one track, where the page already has the track and its owner
  def self.with_commenters
    includes(commenter: [:profile, { avatar_image_attachment: :blob }])
  end

  def self.purge_destroyable(limit: nil, dry_run: false)
    scope = destroyable
    scope = scope.limit(limit) if limit
    return scope.count if dry_run

    # No callbacks: soft deletion already dropped the counts, and old blog comments can't load their parent.
    scope.in_batches(of: 1000).delete_all
  end

  has_many :replies, as: :commentable, class_name: 'Comment'

  # optional user who made the comment
  belongs_to :commenter,
    -> { with_deleted },
    class_name: 'User',
    optional: true

  # optional user who is *recieving* the comment
  # this helps simplify a user lookup of all comments across tracks/playlists/whatever
  belongs_to :user, optional: true

  belongs_to :commentable, polymorphic: true, touch: true

  belongs_to :possibly_deleted_asset,
    -> { with_deleted },
    class_name: 'Asset',
    foreign_key: 'commentable_id',
    optional: true

  # old blog comments can have the same commentable_id as an asset
  def possibly_deleted_asset
    super if commentable_type == 'Asset'
  end

  validates_length_of :body, within: 1..2000

  before_create :disallow_dupes, :set_user
  after_create :increment_counters
  after_destroy :decrement_counters

  before_save :truncate_user_agent

  include Rakismet::Model
  rakismet_attrs  author: proc { author_name },
    author_email: proc { commenter&.email },
    content: proc { body },
    user_role: proc { role },
    permalink: proc { commentable.try(:full_permalink) }
  # Poor man's anti-spam helper
  def duplicate?
    # Allow single emojis to be posted multiple times
    return false if body.length == 1

    Comment.where(remote_ip: remote_ip, body: body).where('created_at > ?', 1.hour.ago).first.present?
  end

  def disallow_dupes
    throw(:abort) if duplicate?
  end

  def set_user
    self.user = commentable&.user
  end

  # Rakismet is failing to get ip via middleware
  def user_ip
    remote_ip
  end

  def role
    if commenter&.moderator?
      'admin'
    elsif commenter.present?
      'user'
    else
      'guest'
    end
  end

  def author_name
    if commenter
      commenter.login
    else
      'guest'
    end
  end

  def user_logged_in
    !!commenter_id
  end

  def increment_counters
    return if is_spam?

    if commentable.is_a? Asset
      User.increment_counter(:comments_count, commentable.user, touch: true)
      Asset.increment_counter(:comments_count, commentable, touch: true)
    end
  end

  # update_all-based soft-delete/restore cascades bypass the destroy callback,
  # so commands adjust the cached counts in bulk through this.
  def self.adjust_cached_comment_counts(scope, sign)
    countable = scope.where(is_spam: false, commentable_type: 'Asset')
    apply_cached_count_delta(Asset, countable.group(:commentable_id).count, sign)
    apply_cached_count_delta(User, countable.group(:user_id).count, sign)
  end

  def self.apply_cached_count_delta(model, counts_by_id, sign)
    counts_by_id.reject { |id, _| id.nil? }.group_by { |_id, n| n }.each do |n, pairs|
      model.update_counters(pairs.map(&:first), comments_count: sign * n, touch: true)
    end
  end
  private_class_method :apply_cached_count_delta

  # Repairs historical drift by rebuilding comments_count from the live
  # (non-spam, non-deleted) comments. Counters were incremented on create but
  # never decremented on delete until 2026-06.
  def self.recompute_cached_counts!
    recompute_cached_count(Asset, :commentable_id)
    recompute_cached_count(User, :user_id)
  end

  def self.recompute_cached_count(model, key)
    true_counts = where(is_spam: false, commentable_type: 'Asset').group(key).count.reject { |id, _| id.nil? }
    model.with_deleted.where.not(comments_count: 0).update_all(comments_count: 0)
    true_counts.group_by { |_id, n| n }.each do |n, pairs|
      model.with_deleted.where(id: pairs.map(&:first)).update_all(comments_count: n)
    end
  end
  private_class_method :recompute_cached_count

  # Already-soft-deleted comments had their counts dropped at soft-delete time;
  # only decrement when destroying one that's still live and counted.
  def decrement_counters
    return if is_spam? || soft_deleted? || commentable_type != 'Asset'

    User.decrement_counter(:comments_count, user_id, touch: true) if user_id
    Asset.decrement_counter(:comments_count, commentable_id, touch: true)
  end

  def is_deliverable?
    !is_spam? && commentable.instance_of?(Asset) &&
      user.email_comments? && (user != commenter)
  end

  def truncate_user_agent
    self.user_agent = user_agent.try(:slice, 0, 255)
  end

  def self.over_rate_limit_for_ip?(remote_ip)
    Comment.where(remote_ip: remote_ip).where('created_at > ?', 24.hours.ago).count >= 5
  end

  def abuse_from_guest?
    !commenter.present? && Comment.over_rate_limit_for_ip?(remote_ip)
  end

  def banned_word_hits_count
    text = body.to_s.downcase
    BANNED_WORDS.count { |w| text.include?(w) }
  end

  def contains_multiple_banned_words?
    banned_word_hits_count > 1
  end

  def spam_if_banned_words!
    return unless contains_multiple_banned_words?

    self.is_spam = true
    spam!
  end
end

# == Schema Information
#
# Table name: comments
#
#  id               :integer          not null, primary key
#  body             :text(16777215)
#  body_html        :text(16777215)
#  commentable_type :string(255)
#  deleted_at       :datetime
#  is_spam          :boolean          default(FALSE)
#  private          :boolean          default(FALSE)
#  referrer         :string(255)
#  remote_ip        :string(255)
#  user_agent       :string(255)
#  created_at       :datetime
#  updated_at       :datetime
#  commentable_id   :integer
#  commenter_id     :integer
#  user_id          :integer
#
# Indexes
#
#  by_user_id_type_spam_private                                (user_id,commentable_type,is_spam,private)
#  index_comments_on_body                                      (body)
#  index_comments_on_commentable_id                            (commentable_id)
#  index_comments_on_commentable_type_and_is_spam_and_private  (commentable_type,is_spam,private)
#  index_comments_on_commenter_id                              (commenter_id)
#  index_comments_on_deleted_at_and_created_at                 (deleted_at,created_at)
#  index_comments_on_remote_ip                                 (remote_ip)
#
