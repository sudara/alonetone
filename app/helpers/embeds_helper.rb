module EmbedsHelper
  X_CARD_WIDTH = 480
  TRACK_EMBED_HEIGHT = 120

  # these sizes must match embed/_embed.scss: the cover and player bar, then each track row
  PLAYLIST_EMBED_TOP_HEIGHT = 154
  PLAYLIST_EMBED_ROW_HEIGHT = 40
  PLAYLIST_EMBED_MAX_ROWS = 8

  def playlist_embed_height(playlist)
    rows = playlist.embeddable_tracks.size.clamp(1, PLAYLIST_EMBED_MAX_ROWS)
    PLAYLIST_EMBED_TOP_HEIGHT + (rows * PLAYLIST_EMBED_ROW_HEIGHT)
  end

  def playlist_embed_code(playlist)
    embed_code(embed_playlist_url(playlist.user, playlist),
      height: playlist_embed_height(playlist),
      title: "#{playlist.title} by #{playlist.user.name} on alonetone")
  end

  # to_str drops html_safe, so that a view shows the code as text instead of an iframe
  def embed_code(url, height:, title:)
    tag.iframe(src: url, width: '100%', height: height, title: title,
      loading: 'lazy', allow: 'autoplay', style: 'border:0').to_str
  end
end
