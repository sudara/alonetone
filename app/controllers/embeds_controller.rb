class EmbedsController < ApplicationController
  layout 'embed'

  # other sites frame these pages, so they must not touch the session cookie
  skip_before_action :is_sudo, :set_theme
  before_action :skip_session, :allow_framing, :find_user

  def playlist
    @playlist = @user.playlists.find_by!(permalink: params[:id])
    not_found unless @playlist.embeddable?
    @tracks = @playlist.embeddable_tracks
  end

  def track
    @asset = @user.assets.find_by!(permalink: params[:id])
    not_found unless @asset.embeddable?
  end

  protected

  def show_404
    render :unavailable, status: :not_found, formats: :html
  end

  private

  # the cookie store rewrites a session cookie on every request unless told to skip
  def skip_session
    request.session_options[:skip] = true
  end

  def allow_framing
    response.headers.delete('X-Frame-Options')
  end
end
