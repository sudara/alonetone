class AddIndexesForRecentFavoritesAndPlaylists < ActiveRecord::Migration[8.1]
  def change
    add_index :tracks, %i[is_favorite deleted_at created_at],
      name: :index_tracks_on_favorite_deleted_created,
      algorithm: :inplace
    add_index :playlists, %i[published is_favorite deleted_at published_at],
      name: :index_playlists_on_published_favorite_deleted_published_at,
      algorithm: :inplace
  end
end
