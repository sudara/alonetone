require "rails_helper"

RSpec.describe EmbedsController, type: :request do
  let(:artist) { users(:will_studd) }
  let(:playlist) { playlists(:will_studd_rockfort) }
  let(:asset) { assets(:will_studd_rockfort_combalou) }

  context "when the artist is a moderator" do
    before { artist.update_column(:moderator, true) }

    it "shows a playlist with a row for each track" do
      get embed_playlist_path(artist, playlist)

      expect(response).to be_successful
      expect(response.body.scan('data-tracklist-target="track"').size).to eq(playlist.tracks.count)
      expect(response.body).to include(user_show_track_in_playlist_path(artist, playlist, asset, format: :mp3))
    end

    it "shows a track" do
      get embed_track_path(artist, asset)

      expect(response).to be_successful
      expect(response.body).to include(user_track_path(artist, asset, format: :mp3))
    end

    it "lets other sites frame the page" do
      get embed_playlist_path(artist, playlist)

      expect(response.headers['X-Frame-Options']).to be_nil
    end

    it "does not rewrite the session cookie of a logged in visitor" do
      create_user_session(artist)

      [embed_playlist_path(artist, playlist), embed_track_path(artist, asset)].each do |path|
        get path

        expect(response).to be_successful
        expect(response.headers['Set-Cookie']).to be_blank
      end
    end

    it "links the logo, with no text, to the page on alonetone" do
      pages = {
        embed_playlist_path(artist, playlist) => user_playlist_path(artist, playlist),
        embed_track_path(artist, asset) => user_track_path(artist, asset)
      }

      pages.each do |embed_path, page_path|
        get embed_path

        logo = Nokogiri::HTML.parse(response.body).at_css('a.embed_logo')
        expect(logo['href']).to eq(page_path)
        expect(logo['aria-label']).to end_with('on alonetone')
        expect(logo.text.strip).to be_empty
      end
    end

    it "opens links outside the frame" do
      get embed_playlist_path(artist, playlist)

      expect(response.body).to include('<base target="_blank">')
    end

    it "leaves a private track out of a playlist" do
      asset.update_column(:private, true)
      get embed_playlist_path(artist, playlist)

      expect(response).to be_successful
      expect(response.body.scan('data-tracklist-target="track"').size).to eq(playlist.tracks.count - 1)
      expect(response.body).not_to include(asset.title, asset.permalink)
    end

    it "leaves out a track by an artist who is not a moderator" do
      guest_asset = assets(:henri_willig_the_goat)
      playlist.tracks.create!(asset: guest_asset, user: artist)
      get embed_playlist_path(artist, playlist)

      expect(response).to be_successful
      expect(response.body).not_to include(guest_asset.permalink)
    end

    it "404s for a private playlist" do
      playlist.update_column(:published, false)
      get embed_playlist_path(artist, playlist)

      expect(response).to have_http_status(:not_found)
      expect(response.headers['X-Frame-Options']).to be_nil
    end

    it "404s for a favorites playlist" do
      playlist.update_column(:is_favorite, true)
      get embed_playlist_path(artist, playlist)

      expect(response).to have_http_status(:not_found)
    end

    it "404s for a private track" do
      asset.update_column(:private, true)
      get embed_track_path(artist, asset)

      expect(response).to have_http_status(:not_found)
    end

    it "404s for a track that does not exist" do
      get embed_track_path(artist, 'nope')

      expect(response).to have_http_status(:not_found)
    end

    it "404s with the html page when a client asks for another format" do
      get embed_track_path(artist, 'nope'), headers: { 'Accept' => 'application/json' }

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include('This music is not available')
    end
  end

  context "when the artist is not a moderator" do
    it "404s for a playlist" do
      get embed_playlist_path(artist, playlist)

      expect(response).to have_http_status(:not_found)
    end

    it "404s for a track" do
      get embed_track_path(artist, asset)

      expect(response).to have_http_status(:not_found)
    end
  end
end
