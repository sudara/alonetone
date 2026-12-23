require 'rails_helper'

RSpec.describe EmbedsHelper, type: :helper do
  let(:playlist) { playlists(:will_studd_rockfort) }

  describe '#embed_code' do
    it 'builds an iframe that points at the embed page' do
      code = helper.embed_code('https://alonetone.com/willstudd/playlists/rockfort/embed', height: 300, title: 'Rockfort')

      expect(code).to start_with('<iframe ')
      expect(code).to include('src="https://alonetone.com/willstudd/playlists/rockfort/embed"', 'height="300"', 'title="Rockfort"')
    end

    it 'escapes the title' do
      code = helper.embed_code('https://alonetone.com/x/embed', height: 300, title: '"><script>')

      expect(code).not_to include('<script>')
    end

    it 'returns plain text so that views escape it for display' do
      expect(helper.embed_code('https://alonetone.com/x/embed', height: 300, title: 'x')).not_to be_html_safe
    end
  end

  describe '#playlist_embed_height' do
    before { playlist.user.update_column(:moderator, true) }

    it 'grows with the number of tracks that the embed shows' do
      short = helper.playlist_embed_height(playlist)
      playlist.tracks.create!(asset: assets(:will_studd_appellation_controlee), user: playlist.user)

      expect(helper.playlist_embed_height(playlist.reload)).to eq(short + EmbedsHelper::PLAYLIST_EMBED_ROW_HEIGHT)
    end

    it 'does not count a private track' do
      full = helper.playlist_embed_height(playlist)
      assets(:will_studd_rockfort_combalou).update_column(:private, true)

      expect(helper.playlist_embed_height(playlist.reload)).to eq(full - EmbedsHelper::PLAYLIST_EMBED_ROW_HEIGHT)
    end

    it 'stops growing once the track list scrolls' do
      allow(playlist).to receive(:embeddable_tracks).and_return(Array.new(8))
      at_limit = helper.playlist_embed_height(playlist)
      allow(playlist).to receive(:embeddable_tracks).and_return(Array.new(40))

      expect(helper.playlist_embed_height(playlist)).to eq(at_limit)
    end
  end
end
