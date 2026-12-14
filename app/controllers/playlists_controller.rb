class PlaylistsController < ApplicationController
  include Listens

  before_action :find_user, except: :all
  before_action :find_playlists, except: %i[index new create all sort]
  before_action :require_login, except: %i[index show all]

  def all
    @playlist_pagy, @playlists = pagy(Playlist.recently_published.only_public.with_preloads, limit: 30)
  end

  # all user's playlists
  def index
    @page_title = @description = "#{@user.name}'s albums and playlists"
    set_playlists
  end

  def sort
    params[:playlist].each_with_index do |id, position|
      @user.playlists.find(id).update_column(:position, position + 1)
    end
    head :ok
  end

  def favorites
    @playlist = @user.favorites
    redirect_to user_playlist_path(@user, @playlist)
  end

  def show
    find_asset_in_playlist
    @comments = @asset.comments.with_commenters.public_or_private(display_private_comments?) if @asset
    respond_to do |format|
      format.html do
        lazily_create_waveform_if_needed if @asset
        @page_title = @description = "#{@playlist.title} by #{@user.name}"
        if turbo_frame_request? && @asset
          render partial: '/shared/asset'
        else
          set_playlist_assets
        end
      end
      format.mp3 do
        listen(@asset, register: true)
      end
      format.xml
    end
  end

  def new
    @playlist = @user.playlists.build
  end

  def edit
    set_edit_variables
    @page_title = "Editing \"#{@playlist.title}\" by #{@user.name}"
  end

  def add_track
    id = params[:asset_id].split("_")[1]
    asset = Asset.find(id)
    @track = @playlist.tracks.create(asset: asset, user: @user)
    render plain: @track.id
  end

  def attach_pic
    cover_image = params.dig(:pic, :pic)
    if cover_image && @playlist.update(cover_image: cover_image)
      flash[:notice] = 'Picture updated!'
    else
      flash[:error] = 'Whups, picture not updated! Try again.'
    end
    redirect_to edit_user_playlist_path(@user, @playlist)
  end

  def remove_track
    @track = @playlist.tracks.find(params[:track_id])
    @track&.destroy
    head :ok
  rescue ActiveRecord::RecordNotFound
    head(:bad_request)
  end

  def sort_tracks
    # get the params for this playlist
    params["track"].each_with_index do |id, position|
      @playlist.tracks.find(id).update_column(:position, position + 1)
    end
    head :ok
  rescue ActiveRecord::RecordNotFound, NoMethodError
    head(:bad_request)
  end

  def create
    @playlist = @user.playlists.build(playlist_params)
    if @playlist.save
      flash[:notice] = 'Great, go ahead and add some tracks'
      redirect_to edit_user_playlist_path(@user, @playlist), status: :see_other
    else
      render action: "new", status: :unprocessable_content
    end
  end

  def update
    is_private = params[:playlist].delete(:is_private)
    if @playlist.update(playlist_params)
      @playlist.is_private = is_private
      redirect_to edit_user_playlist_path(@user, @playlist), notice: 'Playlist was successfully updated.', status: :see_other
    else
      set_edit_variables
      render action: "edit", status: :unprocessable_content
    end
  end

  def destroy
    @playlist.destroy
    flash[:notice] = "That playlist is toast."
    redirect_to(user_home_url(@user), status: :see_other)
  end

  protected

  def find_asset_in_playlist
    return unless params[:asset_id].present?

    asset_ids = Track.where(playlist: @playlist).select(:asset_id)
    @asset = Asset.where(id: asset_ids, permalink: params[:asset_id]).take!
  end

  def playlist_params
    params.require(:playlist).permit(:cover_image, :title, :year, :is_private, :link1, :link2, :link3, :credits)
  end

  def set_edit_variables
    @tracks = @playlist.tracks.joins(:asset)
    preload_filenames(@tracks.map(&:asset))
    @assets_pagy, @assets = pagy(@user.assets.recent, page_key: 'uploads_page', limit: 10)
  end

  def set_playlists
    @playlists = current_user_is_admin_or_owner?(@user) ?
                      @user.playlists.include_private :
                      @user.playlists.only_public

    set_right_and_left_playlists if @playlists.present?
  end

  def set_right_and_left_playlists
    middle = (@playlists.size + 1) / 2
    @playlists_left  = @playlists[0...middle]
    @playlists_right = @playlists[middle..]
  end

  def authorized?
    current_user_is_mod_or_owner?(@user)
  end

  def find_playlists
    permalink = params[:permalink] || params[:id]
    @playlist = @user.playlists.where(permalink: permalink).first || @user.playlists.where(id: permalink).take!
  end

  def set_playlist_assets
    @playlist_assets = @playlist.assets
      .select(:id, :user_id, :title, :permalink, :length, 'tracks.position AS track_position')
      .preload(:user)
    preload_filenames(@playlist_assets)
  end

  def preload_filenames(assets)
    # A track without a title shows the name of its audio file
    untitled = assets.select { |asset| asset.title.blank? }
    return if untitled.empty?

    ActiveRecord::Associations::Preloader.new(records: untitled, associations: { audio_file_attachment: :blob }).call
  end
end
