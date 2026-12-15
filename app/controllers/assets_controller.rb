class AssetsController < ApplicationController
  include Listens

  before_action :find_user, except: %i[radio latest new]
  before_action :find_asset, only: %i[edit update destroy stats spam unspam]
  before_action :find_published_asset, only: %i[show stats waveform]

  # we check to see if the current_user is authorized based on the asset.user
  before_action :require_login, except: %i[index show latest radio listen_feed waveform]
  before_action :check_new_user_abuse, only: %i[new create]

  # home page
  def latest
    if stale?(Asset.last_updated)
      @page_title = @description = "Latest Music"
      @tab = 'home'
      load_homepage
      respond_to :html
    end
  end

  def set_related_user_variables
    all_user_tracks = @user.assets
    @hot_tracks_this_week = all_user_tracks.hottest.limit(5)
    @most_fav_tracks = all_user_tracks.favorited.limit(5)
    @most_commented_tracks = all_user_tracks.most_commented.limit(5)
    @most_listened_to_tracks = all_user_tracks.most_listened.limit(5)
  end

  # user's home page
  def index
    @page_title = "#{@user.name}'s Music"
    set_related_user_variables
    if current_user_is_admin_or_owner?(@user)
      @assets = @user.assets
    else
      @assets = @user.assets.published
    end
    @pagy, @assets = pagy(@assets.recent)

    respond_to do |format|
      format.html # index.rhtml
      format.xml  { render xml: @assets.to_xml }
      format.rss  { render xml: @assets.to_xml }
    end
  end

  def show
    respond_to do |format|
      format.html do
        check_for_missing_attachment
        lazily_create_waveform_if_needed
        @assets = [@asset]
        set_related_show_variables
      end
      format.mp3 do
        listen(@asset)
      end
    end
  end

  def waveform
    lazily_create_waveform_if_needed
    render json: { points: WaveformToSvg.new(@asset.audio_feature&.waveform).points }
  end

  def radio
    raise ActionController::RoutingError, 'Page Not Found' unless radio_channel_exists? && radio_page_size_allowed?

    params[:source] = (params[:source] || cookies[:radio] || 'latest')
    raise ActionController::RoutingError, 'Page Not Found' if params[:source] == 'spam' && !moderator?

    @channel = params[:source].humanize
    if !logged_in? && %w[those_you_follow songs_you_have_not_heard mangoz_shuffle your_favorite_alonetoners].include?(params[:source])
      flash[:error] = "Sorry. Page you've been looking for is not found."
      raise ActionController::RoutingError, 'Page Not Found'
    end
    @page_title = "#{@channel} radio"
    tracks = Asset.radio(params[:source], current_user)
    @pagy, @assets = pagy(tracks, limit: params[:items]&.to_i, count: Asset.radio_depth(tracks))
    raise ActionController::RoutingError, 'Page Not Found' unless @pagy.in_range?
  end

  def top
    top = params[:top] && params[:top].to_i < 50 ? params[:top] : 40
    @page_title = "Top #{top} tracks"
    @assets = Asset.published.limit(top).order('hotness DESC')
    respond_to do |wants|
      wants.html
      wants.rss
    end
  end

  def search
    @assets = Asset.published.where("assets.filename LIKE ? OR assets.title LIKE ?",
      "%#{params[:search]}%", "%#{params[:search]}%")
      .limit(10)
    render partial: 'results', layout: false
  end

  def new
    redirect_to signup_path unless logged_in?
    @user = current_user
    @tab = 'upload' if current_user == @user
    @asset = Asset.new
    @page_title = "Upload New Track"
  end

  def edit
    check_for_missing_attachment
    @single_track_page = true
  end

  def mass_edit
    @assets = [@user.assets.where(id: params[:assets])].flatten if params[:assets] # expects comma seperated list of ids
    @assets = @user.assets unless @assets.present?
  end

  def create
    @assets = assets
    @playlists = playlists

    flashes = ""
    live_assets = []

    @assets.each do |asset|
      if asset.new_record?
        flashes += "'#{CGI.escapeHTML asset.mp3_file_name}' failed to upload. Please double check that it's an Mp3.<br/>"
        next
      end

      flashes += "#{CGI.escapeHTML asset.mp3_file_name} uploaded successfully!<br/>"
      if asset.spam? # makes an api call
        AssetCommand.new(asset).mark_spam_and_soft_delete
      else
        live_assets << asset
      end
    end

    if @playlist
      flash[:ok] = "#{flashes}<br/>You had ID3 tags in place so we created an album for you".html_safe
      redirect_to edit_user_playlist_path(@user, @playlist)
    elsif live_assets.present?
      notify_followers_of(live_assets)
      if live_assets.count == 1
        redirect_to edit_user_track_path(current_user, live_assets.first)
      else
        flash[:ok] = "#{flashes}<br/>Check the title and add a description for your tracks".html_safe
        redirect_to mass_edit_user_tracks_path(current_user, assets: live_assets.collect(&:id))
      end
    elsif @assets.present?
      # Everything we got was soft-deleted as spam. Don't tip off the uploader.
      flash[:ok] = flashes.html_safe
      redirect_to user_tracks_path(current_user)
    else
      flash[:error] = "Oh noes! Either that file was not an mp3 or you didn't actually pick a file to upload."
      redirect_to new_user_track_path(current_user)
     end
  end

  def update
    result = @asset.update(asset_params)
    # Spam detection temporarily disabled as of Dec 2019
    # @asset.update_attribute(:is_spam, @asset.spam?)
    @asset.publish! if params[:commit] == 'Publish'

    if turbo_frame_request?
      result ? head(:ok) : render('edit', status: :unprocessable_content)
    else
      if result
        # Turbo Drive's redirect-follow contract requires :see_other after non-GET form submissions.
        redirect_to user_track_url(@asset.user.login, @asset.permalink),
          ok: 'Saved!', status: :see_other
      else
        flash[:error] = "There was an issue with updating that track"
        render :edit
      end
    end
  end

  def destroy
    AssetCommand.new(@asset).soft_delete_with_relations

    flash[:ok] = "We threw the puppy away. No one can listen to it again " \
                 "(unless you reupload it, of course ;)"

    redirect_to user_tracks_url(current_user), status: :see_other
  end

  def stats
    respond_to(&:xml)
  end

  def listen_feed
    @tracks = @user.new_tracks_from_followees(15)
    respond_to(&:rss)
  end

  protected

  def radio_channel_exists?
    params[:source].nil? || Asset::Radio::CHANNELS.include?(params[:source])
  end

  # Only the plain number passes, so "012" or "12abc" can't be more URLs for the same page.
  def radio_page_size_allowed?
    return true if params[:items].nil?

    size = params[:items].to_i
    size.to_s == params[:items] && size.between?(1, Asset::Radio::MAX_LIMIT)
  end

  def notify_followers_of(assets)
    @user.followers.includes(:settings).where('settings.email_new_tracks = ?', true).pluck(:id).each do |follower_id|
      AssetNotificationJob.set(wait: 10.minutes).perform_later(asset_ids: assets.map(&:id), user_id: follower_id)
    end
  end

  def asset_params
    params.require(:asset).permit(
      :audio_file,
      :credits,
      :description,
      :name,
      :title,
      :user,
      :user_id,
      :youtube_embed
    )
  end

  def check_for_missing_attachment
    unless @asset.audio_file.attached?
      flash.now[:error] = "Uh oh, there's no longer an mp3 attached to this track.<br/>
        Please edit it and click 'upload a new version' to add the mp3"
    end
  end

  def track_not_found
    raise ActionController::RoutingError, 'Track Not Found'
  end

  def user_has_tracks_from_followees?
    logged_in? && current_user.has_followees?
  end

  def uploaded_files
    params.fetch(:asset_data, []).reject do |item|
      item.try(:starts_with?, 'http')
    end
  end

  def selected_urls
    params.fetch(:asset_data, []).select do |item|
      item.try(:starts_with?, 'http')
    end
  end

  DONT_PUBLISH_RE = /don't publish/

  def dont_publish_param?
    DONT_PUBLISH_RE.match?(params[:commit].to_s)
  end

  def asset_attributes
    {
      private: dont_publish_param?,
      user_agent: request.user_agent
    }
  end

  def playlist_attributes
    {
      published: !dont_publish_param?
    }
  end

  def upload
    @upload ||= Upload.process(
      user: current_user,
      files: uploaded_files,
      asset_attributes: asset_attributes,
      playlist_attributes: playlist_attributes
    )
  end

  def downloads
    @downloads ||= selected_urls.map do |url|
      Download.process(
        user: current_user,
        url: url,
        asset_attributes: asset_attributes,
        playlist_attributes: playlist_attributes
      )
    end
  end

  def assets
    upload.assets +
      downloads.inject([]) { |accumulator, download| accumulator + download.assets }
  end

  def playlists
    upload.assets +
      downloads.inject([]) { |accumulator, download| accumulator + download.playlists }
  end

  def throttle_per_user(records, per_user:, total:)
    counts = Hash.new(0)
    records.select { |record| (counts[record.user_id] += 1) <= per_user }.first(total)
  end

  def load_homepage
    @assets = throttle_per_user(Asset.published.latest(30), per_user: 2, total: 5)
    @playlists = throttle_per_user(Playlist.for_home.limit(20), per_user: 1, total: 4)
    @favorites = Track.favorites_for_home
    @popular = Asset.published.order(hotness: :desc).limit(5)
    @comments = admin? ? Comment.last_5_private : Comment.to_other_members.last_5_public
    @followee_tracks = current_user.new_tracks_from_followees(5) if user_has_tracks_from_followees?
    preload_homepage
  end

  def preload_homepage
    preload(@playlists, cover_image_attachment: :blob)
    preload(@comments, %i[commentable commenter])
    preload(@favorites, :asset)

    assets = @assets + @popular + @followee_tracks.to_a
    assets += @favorites.map(&:asset) + @comments.filter_map(&:commentable)
    preload(assets + @playlists + @favorites, :user)

    artists = assets.map(&:user)
    preload(artists + @comments.filter_map(&:commenter), [:profile, { avatar_image_attachment: :blob }])
    preload(artists, :settings) unless logged_in?
  end

  def preload(records, associations)
    ActiveRecord::Associations::Preloader.new(records: records, associations: associations).call
  end

  def set_related_show_variables
    @listens = @asset.listens
    @comments = @asset.comments.with_preloads.public_or_private(display_private_comments?)
    @listeners = @asset.recent_listeners(limit: 6).with_preloads
    @favoriters = @asset.favoriters.with_preloads
    @page_title = "#{@asset.name} by #{@user.name}"
    @description = @page_title + " - #{@asset[:description]}"
    @single_track = true
  end

  def authorized?
    # admin or the owner of the asset can edit/update/delete
    !dangerous_action? || current_user_is_mod_or_owner?(@user) ||
      (@asset && current_user_is_mod_or_owner?(@asset.user))
  end

  def dangerous_action?
    %w[destroy update edit create spam unspam].include? action_name
  end

  def new_user_potentially_abusive?
    current_user.brand_new? && current_user.assets_count >= 25
  end

  def check_new_user_abuse
    return unless new_user_potentially_abusive?

    @upload_disabled = true

    case action_name
    when "new"
      flash.now[:error] = "To prevent abuse, new users are limited to 25 " \
                          "uploads in their first day. Come back tomorrow!"
    when "create"
      flash[:error] = "To prevent abuse, new users are limited to 25 " \
                          "uploads in their first day. Come back tomorrow!"
      redirect_to new_user_track_path(current_user)
    end
  end
end
