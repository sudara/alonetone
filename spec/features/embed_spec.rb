require "rails_helper"

RSpec.describe 'embed player', type: :feature, js: true do
  include EmbedsHelper

  let(:playlist) { playlists(:will_studd_rockfort) }

  before { users(:will_studd).update_column(:moderator, true) }

  def loaded_mp3_count
    page.evaluate_script("performance.getEntriesByType('resource').filter((e) => e.name.includes('.mp3')).length")
  end

  it 'shows the first track before anything plays, then plays from the bar and from a row' do
    visit embed_playlist_path('willstudd', 'rockfort')

    expect(page).to have_css('#player.visible .player_title', text: assets(:will_studd_rockfort_combalou).name)
    expect(page).to have_no_css('.embed_tracklist li.is-current')
    # the mp3 request is what counts a listen, so showing the embed must not make one
    expect(loaded_mp3_count).to eq(0)

    find('#player .player_play').click
    expect(page).to have_css('.embed_tracklist li:first-child.is-current')

    all('.embed_tracklist button')[1].click
    expect(page).to have_css('.embed_tracklist li:nth-child(2).is-current')
  end

  it 'plays a single track from the bar' do
    visit embed_track_path('willstudd', 'combalou')

    expect(page).to have_css('#player.visible .player_title', text: assets(:will_studd_rockfort_combalou).name)

    find('#player .player_play').click
    expect(page).to have_css('.embed_track.is-current')
  end

  it 'offers the code to the owner below the playlist and its credits' do
    page.current_window.resize_to(1200, 900)

    logged_in(:will_studd) do
      visit user_playlist_path('willstudd', 'rockfort')
      expect(page).to have_css('.playlist_embed .eyes_only_tape', text: 'FOR YOUR EYES ONLY')
      expect(page).to have_button('Copy code')

      edges = page.evaluate_script(<<~JS)
        (() => {
          const box = (selector) => document.querySelector(selector).getBoundingClientRect()
          return { credits: box('.playlist_credits').bottom, sidebar: box('.playlist_sidebar').bottom, embed: box('.playlist_embed').top }
        })()
      JS
      expect(edges['embed']).to be >= edges['credits']
      expect(edges['embed']).to be >= edges['sidebar']

      first('ul.tracklist a.position_name_time').click
      expect(page).to have_css('.track_content .track_post')
      expect(page.evaluate_script("document.querySelector('#playlist_and_track_content').style.paddingBottom")).to eq('')

      page.current_window.resize_to(375, 800)
      expect(page.evaluate_script('document.documentElement.scrollWidth <= window.innerWidth')).to eq(true)
    end
  end

  [320, 600, 900].each do |width|
    it "fits every track row in the iframe height from the copy-paste code, at #{width}px wide" do
      page.current_window.resize_to(width, playlist_embed_height(playlist))
      visit embed_playlist_path('willstudd', 'rockfort')
      expect(page).to have_css('#player.visible')

      list = page.evaluate_script(<<~JS)
        (() => {
          const list = document.querySelector('.embed_tracklist')
          return { content: list.scrollHeight, space: list.clientHeight, viewport: [window.innerWidth, window.innerHeight] }
        })()
      JS
      expect(list['viewport']).to eq([width, playlist_embed_height(playlist)])
      expect(list['content']).to be <= list['space']
    end
  end
end
