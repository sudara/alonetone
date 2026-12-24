require 'rails_helper'

RSpec.describe Admin::CommentsController, type: :request do
  before do
    create_user_session(users(:sudara))
  end

  describe "spam for individual comments" do
    let(:comment) { comments(:valid_comment_on_asset_by_guest) }

    it "should mark comments as spam and soft-delete them" do
      akismet_stub_submit_spam
      expect(comment.is_spam).to eq(false)
      put "/admin/comments/#{comment.id}/spam"
      spammed = Comment.with_deleted.find(comment.id)
      expect(spammed.is_spam).to eq(true)
      expect(spammed.soft_deleted?).to be(true)
    end

    it "decrements the cached comment counts" do
      akismet_stub_submit_spam
      asset = comment.commentable
      receiver = asset.user
      expect { put spam_admin_comment_path(comment.id) }
        .to change { receiver.reload.comments_count }.by(-1)
        .and change { asset.reload.comments_count }.by(-1)
    end

    it "keeps soft-deleted spam under the spam filter but out of the default list" do
      akismet_stub_submit_spam
      put spam_admin_comment_path(comment.id)

      get admin_comments_path(filter_by: 'is_spam')
      expect(response.body).to include("comment_#{comment.id}")

      get admin_comments_path
      expect(response.body).not_to include("comment_#{comment.id}")
    end

    it "should update RAKISMET" do
      expect(Rakismet).to receive(:akismet_call)
      put spam_admin_comment_path(comment.id)
    end

    it "should render a turbo_stream replacing the comment row" do
      akismet_stub_submit_spam
      put spam_admin_comment_path(comment.id), as: :turbo_stream
      expect(response.media_type).to eq Mime[:turbo_stream]
      expect(response.body).to include(%(action="replace"))
      expect(response.body).to include(%(target="comment_#{comment.id}"))
    end
  end

  describe "unspam individual comments" do
    # asset id 1 is needed for comment's commentable to return true
    # for is_deliverable?
    let!(:asset) { assets(:valid_mp3) }
    let(:comment) { comments(:public_spam_comment_on_asset_by_user) }

    it "should unspam the comment" do
      akismet_stub_submit_ham
      put unspam_admin_comment_path(comment.id)
      expect(comment.reload.is_spam).to eq(false)
    end

    it "should update RAKISMET" do
      expect(Rakismet).to receive(:akismet_call)
      put unspam_admin_comment_path(comment.id)
    end

    it "should render a turbo_stream replacing the comment row" do
      akismet_stub_submit_ham
      put unspam_admin_comment_path(comment.id), as: :turbo_stream
      expect(response.media_type).to eq Mime[:turbo_stream]
      expect(response.body).to include(%(action="replace"))
      expect(response.body).to include(%(target="comment_#{comment.id}"))
    end
  end

  describe "searching" do
    def found(query)
      get admin_comments_path(q: query)
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css('main [id^="comment_"]').map { |row| row['id'].delete_prefix('comment_').to_i }
    end

    let(:by_henri) { comments(:private_comment_on_asset_by_user, :public_comment_on_asset_by_user).map(&:id) }

    it "finds comments by a phrase in the text" do
      expect(found('your best work')).to match_array(
        comments(:public_comment_on_asset_by_user, :public_comment_on_asset_by_guest, :another_public_comment_on_asset_by_user).map(&:id)
      )
    end

    it "finds comments by the start of a word" do
      expect(found('soft_del')).to eq([comments(:public_comment_soft_deletion_relations).id])
    end

    it "finds comments by the commenter's login or email" do
      expect(found('henri_willig')).to match_array(by_henri)
      expect(found('@henri_willig')).to match_array(by_henri)
      expect(found('henriwillig@example.com')).to match_array(by_henri)
    end

    it "finds comments by IP address" do
      expect(found('127.0.0.8')).to eq([comments(:public_comment_soft_deletion_relations).id])
    end

    it "finds removed spam, but not comments that were deleted for another reason" do
      spam = comments(:public_spam_comment_on_asset_by_user)
      spam.soft_delete
      expect(found("don't forget spam")).to eq([spam.id])

      comments(:public_comment_soft_deletion_relations).soft_delete
      expect(found('127.0.0.8')).to be_empty
    end

    it "survives search operators and symbols" do
      ['"', '+-', '""', '*', '@', '%', '(great', '~<>', "'", '\\', '🎸', 'a' * 300].each { |query| found(query) }
    end

    it "keeps the query in the box and shows every comment for an empty search" do
      get admin_comments_path(q: 'best work')
      expect(Nokogiri::HTML(response.body).at_css('input[name="q"]')['value']).to eq('best work')

      get admin_comments_path
      everything = response.body.scan(/id="comment_\d+"/).size
      get admin_comments_path(q: ' ')
      expect(response.body.scan(/id="comment_\d+"/).size).to eq(everything)
    end
  end

  describe "#index" do
    def row_for(comment)
      Nokogiri::HTML(response.body).at_css("#comment_#{comment.id}")
    end

    it "links to the comment on the public page of its track" do
      comment = comments(:public_comment_on_asset_by_user)
      track = comment.commentable

      get admin_comments_path

      link = row_for(comment).css('a').find { |a| a.text == track.name }
      expect(link['href']).to eq(user_track_path(track.user, track, anchor: "comment_#{comment.id}"))
      expect(row_for(comment).text.squish)
        .to start_with("@#{comment.commenter.login} commented on #{track.name} by #{track.user.login}")
    end

    it "says guest when the commenter had no account" do
      comment = comments(:public_comment_on_asset_by_guest)
      track = comment.commentable

      get admin_comments_path

      expect(row_for(comment).text.squish).to start_with("guest commented on #{track.name} by #{track.user.login}")
    end

    it "names a deleted track without a link, because it has no public page" do
      comment = comments(:public_comment_on_asset_by_user)
      track = comment.commentable
      track.soft_delete

      get admin_comments_path

      expect(row_for(comment).text).to include(track.name)
      expect(row_for(comment).css('a').map(&:text)).not_to include(track.name)
    end

    it "does not name a track on an old blog comment with the same id as a track" do
      comment = comments(:public_comment_on_asset_by_user)
      track = comment.commentable
      comment.update_columns(commentable_type: 'Update')

      get admin_comments_path

      expect(row_for(comment).text).not_to include(track.name)
      expect(row_for(comment).text).not_to include('commented on')
    end

    it "mutes spam rows without a danger border" do
      comment = comments(:public_spam_comment_on_asset_by_user)

      get admin_comments_path

      doc = Nokogiri::HTML(response.body)
      row = doc.at_css("#comment_#{comment.id}")
      expect(row['class']).not_to include('border-danger')
      expect(row.at_css('.opacity-70')).to be_present
      expect(row.text).to include('spam')
    end
  end
end
