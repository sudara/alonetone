# frozen_string_literal: true

require "rails_helper"

RSpec.describe PlaylistsController, type: :request do
  context "a visitor" do
    it "sees a playlist without a cover image" do
      get "/williamshatner/playlists/bills-favorites"
      expect(response).to be_successful
    end

    it "sees a playlist with a cover image" do
      get "/willstudd/playlists/rockfort"
      playlist = playlists(:will_studd_rockfort)
      expect(response).to be_successful
      expect(response.body).to match_css('link[href]')
    end

    it "does not offer embed code by default" do
      get "/willstudd/playlists/rockfort"

      expect(response.body).not_to include('playlist_embed', 'twitter:player')
    end

    context "when the artist is a moderator" do
      before { users(:will_studd).update_column(:moderator, true) }

      it "offers the embed code to the owner, under the player and not in the sidebar" do
        create_user_session(users(:will_studd))
        get "/willstudd/playlists/rockfort"

        expect(response.body).to match_css('#playlist_and_track_content + .playlist_embed')
        expect(response.body).not_to match_css('.playlist_sidebar .playlist_embed')
        expect(response.body).to match_css('.playlist_embed .eyes_only_tape[aria-hidden="true"]')
        expect(response.body).to include('For your eyes only', 'Only you see this box')
        expect(response.body).to include("&lt;iframe src=&quot;#{embed_playlist_url('willstudd', 'rockfort')}&quot;")
      end

      it "tells an admin who else sees the embed code" do
        create_user_session(users(:sudara))
        get "/willstudd/playlists/rockfort"

        expect(response.body).to include("Only #{users(:will_studd).name} and admins see this box")
        expect(response.body).not_to include('Only you see this box')
      end

      it "does not offer the embed code to a visitor" do
        get "/willstudd/playlists/rockfort"

        expect(response.body).not_to include('playlist_embed')
      end

      it "does not offer the embed code to another artist" do
        create_user_session(users(:jamie_kiesl))
        get "/willstudd/playlists/rockfort"

        expect(response.body).not_to include('playlist_embed')
      end

      it "points the player card at the embed page" do
        get "/willstudd/playlists/rockfort"

        expect(response.body).to include('<meta name="twitter:card" content="player" />')
        expect(response.body).to include(%(<meta name="twitter:player" content="#{embed_playlist_url('willstudd', 'rockfort')}" />))
      end

      it "does not offer embed code for a private playlist" do
        playlists(:will_studd_rockfort).update_column(:published, false)
        create_user_session(users(:will_studd))
        get "/willstudd/playlists/rockfort"

        expect(response).to be_successful
        expect(response.body).not_to include('playlist_embed', 'twitter:player')
      end
    end

    it "is redirected to login when editing a playlist" do
      get edit_user_playlist_path('sudara', 'owp')

      expect(response).to redirect_to('/login')
    end

    it "is redirected to login when updating a playlist" do
      put user_playlist_path('sudara', 'owp'), params: { playlist: { title: 'new title' } }

      expect(response).to redirect_to('/login')
    end

    it "is redirected to login when modifying playlist tracks or cover art" do
      playlist = playlists(:owp)
      track = playlist.tracks.first

      [
        -> { post sort_tracks_user_playlist_path('sudara', 'owp'), params: { track: [track.id] } },
        -> { post add_track_user_playlist_path('sudara', 'owp'), params: { asset_id: "asset_#{assets(:valid_mp3).id}" } },
        -> { get remove_track_user_playlist_path('sudara', 'owp'), params: { track_id: track.id } },
        -> { post attach_pic_user_playlist_path('sudara', 'owp') }
      ].each do |request|
        request.call
        expect(response).to redirect_to('/login')
      end
    end

    it "cannot delete a playlist" do
      expect do
        delete user_playlist_path('sudara', 'owp')
      end.not_to change(Playlist, :count)
      expect(response).to redirect_to('/login')
    end
  end

  context "a musician" do
    let(:user) { users(:jamie_kiesl) }
    before do
      create_user_session(user)
    end

    it "creates a new playlist" do
      post(
        "/jamiek/playlists",
        params: {
          playlist: {
            title: '🧀 THE FUNK 🧀',
            year: '1999'
          }
        }
      )
      expect(response).to be_redirect
      uri = URI.parse(response.headers['Location'])
      expect(uri.path).to start_with('/jamiek/playlists')
      expect(uri.path).to end_with('/edit')
    end
  end

  context "permissions" do
    it "does not let a user edit someone else's playlist" do
      create_user_session(users(:arthur))

      get edit_user_playlist_path('sudara', 'owp')

      expect(response).not_to be_successful
    end

    it "lets a user edit their own playlist" do
      create_user_session(users(:arthur))

      get edit_user_playlist_path('arthur', 'arthurs-playlist')

      expect(response).to be_successful
    end
  end

  context "sorting" do
    it "allows sorting of playlists" do
      create_user_session(users(:sudara))
      order = playlists(:empty, :owp).map { |playlist| playlist.id.to_s }

      post sort_user_playlists_path('sudara'), params: { playlist: order }, headers: { 'X-Requested-With' => 'XMLHttpRequest' }

      expect(response).to be_successful
    end
  end

  context "pagination" do
    it "paginates the available uploads on the edit page" do
      user = users(:arthur)
      create_user_session(user)
      11.times do |i|
        asset = user.assets.build(
          title: "pagination track #{i}",
          permalink: "pagination-track-#{i}",
          mp3_file_name: "pagination-track-#{i}.mp3",
          mp3_content_type: "audio/mpeg",
          mp3_file_size: 3.megabytes,
          private: false
        )
        asset.save(validate: false)
      end

      get edit_user_playlist_path(user.login, 'arthurs-playlist')

      expect(response.body).to include("uploads_page=2")
    end
  end

  context "deleting" do
    it "redirects to user home" do
      create_user_session(users(:arthur))
      delete("/arthur/playlists/mix-tape")
      expect(response).to redirect_to('/arthur')
      expect(response.code).to eql("303")
    end

    it "does not let any old user delete a playlist" do
      create_user_session(users(:arthur))

      expect do
        delete user_playlist_path('sudara', 'owp')
      end.not_to change(Playlist, :count)
      expect(response).not_to be_successful
    end

    it "lets an admin delete any playlist" do
      create_user_session(users(:sudara))

      expect do
        delete user_playlist_path('arthur', 'arthurs-playlist')
      end.to change(Playlist, :count).by(-1)
    end
  end

  context "editing" do
    it "redirects to new permalink" do
      create_user_session(users(:arthur))
      put(
        "/arthur/playlists/mix-tape",
        params: {
          playlist: {
            title: 'Totally New Mix'
          }
        }
      )
      expect(response).to redirect_to('/arthur/playlists/totally-new-mix/edit')
    end

    it "updates published_at" do
      playlist = playlists(:henri_willig_unpublished)
      expect(playlist.published_at).to be_nil
      expect(playlist.published).to be(false)
      create_user_session(users(:henri_willig))

      put user_playlist_path('henri_willig', 'unpublished'),
        params: { playlist: { title: 'unpublished', is_private: false } }

      expect(playlist.reload.published).to be_truthy
      expect(playlist.published_at).not_to be_nil
    end

    it "does not publish if playlist has less than 2 tracks" do
      playlist = playlists(:jamie_kiesl_playlist_with_soft_deleted_tracks)
      expect(playlist.tracks.count).to eq(1)
      create_user_session(users(:jamie_kiesl))

      put user_playlist_path('jamiek', 'jamie-playlist-with-soft-delete'),
        params: { playlist: { title: playlist.title, is_private: "0" } }

      expect(playlist.reload.published_at).to be_nil
    end
  end

  context "cover images" do
    it "lets a user upload a playlist photo" do
      create_user_session(users(:arthur))

      post attach_pic_user_playlist_path('arthur', 'arthurs-playlist'),
        params: { pic: { pic: fixture_file_upload('jeffdoessudara.jpg', 'image/jpeg') } }

      expect(flash[:notice]).to be_present
      expect(response).to redirect_to(edit_user_playlist_path(users(:arthur), 'arthurs-playlist'))
    end

    it "does not let a user upload a new photo for another user" do
      create_user_session(users(:arthur))

      post attach_pic_user_playlist_path('sudara', 'owp'),
        params: { pic: { pic: fixture_file_upload('jeffdoessudara.jpg', 'image/jpeg') } }

      expect(response).to redirect_to('/login')
    end

    it "breaks the homepage cache" do
      playlist = playlists(:arthurs_playlist)
      create_user_session(users(:arthur))

      expect do
        post attach_pic_user_playlist_path('arthur', 'arthurs-playlist'),
          params: { pic: { pic: fixture_file_upload('jeffdoessudara.jpg', 'image/jpeg') } }
      end.to change { playlist.reload.updated_at }
    end
  end

  context "a track in a playlist" do
    it "keeps the first copy active and links to the same URLs the player uses" do
      playlist = playlists(:will_studd_rockfort)
      asset = assets(:will_studd_rockfort_combalou)
      playlist.tracks.create!(asset: asset)
      path = user_show_track_in_playlist_path(playlist.user, playlist, asset)

      get path

      rows = Nokogiri::HTML(response.body).css(".tracklist li[data-track-id='#{asset.id}']")
      expect(rows.size).to eq(2)
      expect(rows.first["class"]).to eq("active")
      expect(rows.last["class"]).not_to eq("active")
      expect(rows.first["data-track-page-url"]).to eq(path)
      expect(rows.first["data-track-url"]).to eq("#{path}.mp3")
      expect(rows.first.at_css("a.position_name_time")["href"]).to eq(path)
      expect(rows.first.at_css("a.play_button")["href"]).to eq("#{path}.mp3")
    end

    it "loads only the selected asset when switching tracks in the frame" do
      playlist = playlists(:will_studd_rockfort)
      asset = assets(:will_studd_rockfort_combalou)
      path = user_show_track_in_playlist_path(playlist.user, playlist, asset)

      queries = capture_queries { get path, headers: { "Turbo-Frame" => "playlist-track" } }

      expect(response).to be_successful
      expect(response.body).to include(asset.name)
      expect(response.body).not_to include("playlist_sidebar")
      expect(queries.grep(/SELECT .* FROM `assets`/).size).to eq(1)
      expect(queries.grep(/\ASELECT `tracks`\./)).to be_empty
    end

    it "rejects a track outside the playlist or removed from it" do
      playlist = playlists(:will_studd_rockfort)
      get user_show_track_in_playlist_path(playlist.user, playlist, assets(:will_studd_appellation_controlee))
      expect(response).to have_http_status(:not_found)

      track = tracks(:will_studd_rockfort_1)
      track.soft_delete
      get user_show_track_in_playlist_path(playlist.user, playlist, track.asset)
      expect(response).to have_http_status(:not_found)
    end

    it "loads the commenters of the track at once" do
      playlist = playlists(:jamie_kiesl_loves)
      asset = assets(:henri_willig_finest_cheese)
      commenters = [users(:william_shatner), users(:sudara), users(:will_studd)]
      commenters.each do |commenter|
        Comment.create!(commentable: asset, commenter: commenter, body: "nice from #{commenter.login}")
      end

      queries = capture_queries { get user_show_track_in_playlist_path(playlist.user, playlist, asset) }
      profile_lookups = queries.filter_map { |sql| sql[/FROM `profiles` WHERE `profiles`.`user_id` = (\d+)/, 1]&.to_i }
      avatar_lookups = queries.filter_map do |sql|
        sql[/`active_storage_attachments`.`record_id` = (\d+) AND `active_storage_attachments`.`record_type` = 'User'/, 1]&.to_i
      end

      expect(response).to be_successful
      expect(response.body).to include("nice from #{commenters.last.login}")
      expect(profile_lookups).not_to include(*commenters.map(&:id))
      expect(avatar_lookups).not_to include(*commenters.map(&:id))
    end

    it "finds the track without a join to its asset and user" do
      playlist = playlists(:jamie_kiesl_loves)

      queries = capture_queries do
        get user_show_track_in_playlist_path(playlist.user, playlist, assets(:henri_willig_finest_cheese))
      end

      expect(response).to be_successful
      expect(queries.grep(/FROM `tracks` LEFT OUTER JOIN/)).to be_empty
    end
  end

  context "the track list of a playlist" do
    it "loads only the sidebar fields and keeps the artist and playlist URLs distinct" do
      playlist = playlists(:william_shatners_favorites)
      asset = assets(:henri_willig_finest_cheese)
      tracks(:william_shatners_favorites_1).update_column(:position, 7)
      path = user_playlist_path(playlist.user, playlist)

      queries = capture_queries { get path }

      expect(response).to be_successful
      row = Nokogiri::HTML(response.body).at_css(".tracklist li")
      expect(row.at_css(".track_position").text.strip).to eq("07.")
      expect(row["data-track-title"]).to eq(asset.name)
      expect(row["data-track-artist"]).to eq(asset.user.name)
      expect(row["data-track-artist-url"]).to eq(user_home_path(asset.user))
      expect(row["data-track-waveform"]).to eq(waveform_user_track_path(asset.user, asset))
      expect(row["data-track-duration"]).to eq(asset.seconds.to_s)
      expect(row["data-track-url"]).to eq(user_show_track_in_playlist_path(playlist.user, playlist, asset, format: :mp3))
      expect(queries.grep(/SELECT `(assets|tracks)`\.\*/)).to be_empty
    end

    it "skips audio file lookups when all tracks have titles" do
      queries = capture_queries { get "/willstudd/playlists/rockfort" }

      expect(response).to be_successful
      expect(response.body).to include(assets(:will_studd_rockfort_combalou).name)
      expect(queries.grep(/FROM `active_storage_attachments`.*'audio_file'/)).to be_empty
    end

    it "loads the audio files of tracks without a title at once" do
      playlist = playlists(:jamie_kiesl_loves)
      untitled = [assets(:henri_willig_finest_cheese), assets(:valid_arthur_mp3)]
      untitled.each { |asset| asset.update_column(:title, nil) }
      blob_ids = untitled.map { |asset| asset.audio_file.blob.id }

      queries = capture_queries { get user_playlist_path(playlist.user, playlist) }
      attachment_lookups = queries.filter_map do |sql|
        sql[/`active_storage_attachments`.`record_id` = (\d+) AND `active_storage_attachments`.`record_type` = 'Asset'/, 1]&.to_i
      end
      blob_lookups = queries.filter_map { |sql| sql[/FROM `active_storage_blobs` WHERE `active_storage_blobs`.`id` = (\d+)/, 1]&.to_i }

      expect(response).to be_successful
      expect(response.body).to include(*untitled.map { |asset| asset.reload.name })
      expect(attachment_lookups).not_to include(*untitled.map(&:id))
      expect(blob_lookups).not_to include(*blob_ids)
    end

    it "leaves out a track whose asset is deleted" do
      playlist = playlists(:jamie_kiesl_loves)
      deleted = assets(:henri_willig_finest_cheese)
      deleted.soft_delete

      get user_playlist_path(playlist.user, playlist)

      expect(response).to be_successful
      expect(response.body).to include(assets(:valid_arthur_mp3).name)
      expect(response.body).not_to include(deleted.name)
    end

    it "lets the owner edit a playlist that has a track whose asset is deleted" do
      playlist = playlists(:jamie_kiesl_loves)
      assets(:henri_willig_finest_cheese).soft_delete
      create_user_session(playlist.user)

      get edit_user_playlist_path(playlist.user, playlist)

      expect(response).to be_successful
      expect(response.body).to include(assets(:valid_arthur_mp3).name)
    end
  end

  describe "someone using the old theme" do
    it "visits a public playlist" do
      create_user_session(users(:william_shatner))

      get user_playlist_path('sudara', 'owp')

      expect(response).to be_successful
    end
  end
end
