import { Application } from '@hotwired/stimulus'
import PlayerController from 'controllers/player_controller'

const mockSetQueue = jest.fn()
const mockToggle = jest.fn()

// the shared stitches mock has no Player, and a cue only matters once an engine exists
jest.mock('@alonetone/stitches', () => ({
  Player: class {
    setQueue(...args) { mockSetQueue(...args) }

    toggle() { mockToggle() }
  },
}))

const tick = () => new Promise((resolve) => setTimeout(resolve, 0))

const queue = [
  { id: 1, title: 'One', artist: 'Artist', trackUrl: '/u/one', waveformUrl: '/u/one/waveform', duration: '65' },
  { id: 2, title: 'Two', artist: 'Artist', trackUrl: '/u/two', waveformUrl: '/u/two/waveform', duration: '30' },
]

const cue = () => window.dispatchEvent(new CustomEvent('tracklist:cue', { detail: { queue, startIndex: 0 } }))

let application

beforeEach(async () => {
  mockSetQueue.mockClear()
  mockToggle.mockClear()
  global.fetch = jest.fn(() => Promise.resolve({ ok: true, json: () => Promise.resolve({ points: '0,0 1,1' }) }))
  document.body.innerHTML = `
    <div id="player" hidden data-controller="player"
         data-action="tracklist:cue@window->player#cue tracklist:play@window->player#load
                      player:trackchanged@document->player#trackChanged">
      <a data-player-target="title"></a>
      <a data-player-target="artist"></a>
      <span data-player-target="time"></span>
      <div data-player-target="waveform" data-action="click->player#seek"></div>
      <div data-player-target="progress"></div>
      <svg><polygon data-player-target="waveformPoints"/></svg>
      <div class="player_play" data-action="click->player#toggle"></div>
      <svg class="largePlaySVG">
        <circle class="outline"/>
        <circle class="dotty"/>
        <circle class="centerCircle"/>
        <path class="icon"/>
        <g class="pauseContainer"><g class="pauseLoopGroup"></g></g>
        <g class="pauseGroup"><line/><line/></g>
      </svg>
    </div>`
  application = Application.start()
  application.register('player', PlayerController)
  await tick()
})

afterEach(() => {
  application.stop()
  document.body.innerHTML = ''
})

describe('player#cue', () => {
  it('shows the first track without loading any audio', async () => {
    cue()
    await tick()

    expect(document.querySelector('#player').hidden).toBe(false)
    expect(document.querySelector('[data-player-target="title"]').textContent).toBe('One')
    expect(document.querySelector('[data-player-target="time"]').textContent).toBe('1:05')
    expect(mockSetQueue).not.toHaveBeenCalled()
  })

  it('plays the cued queue on the first press of play, then toggles', async () => {
    cue()
    await tick()

    document.querySelector('.player_play').click()
    expect(mockSetQueue).toHaveBeenCalledWith(queue, { startIndex: 0, autoplay: true })
    expect(mockToggle).not.toHaveBeenCalled()

    document.querySelector('.player_play').click()
    expect(mockSetQueue).toHaveBeenCalledTimes(1)
    expect(mockToggle).toHaveBeenCalledTimes(1)
  })

  it('ignores a click on the waveform until something plays', async () => {
    cue()
    await tick()
    const player = application.getControllerForElementAndIdentifier(document.querySelector('#player'), 'player')
    const progress = jest.spyOn(player.timeline, 'progress')

    document.querySelector('[data-player-target="waveform"]').click()

    expect(progress).not.toHaveBeenCalled()
  })

  it('fetches the waveform once when the cued track starts', async () => {
    cue()
    await tick()
    document.dispatchEvent(new CustomEvent('player:trackchanged', { detail: { track: queue[0] } }))
    await tick()

    expect(global.fetch).toHaveBeenCalledTimes(1)
    expect(document.querySelector('[data-player-target="waveformPoints"]').getAttribute('points')).toBe('0,0 1,1')

    document.dispatchEvent(new CustomEvent('player:trackchanged', { detail: { track: queue[1] } }))
    expect(global.fetch).toHaveBeenCalledTimes(2)
  })

  it('drops the cue when a row starts playback', async () => {
    cue()
    await tick()
    window.dispatchEvent(new CustomEvent('tracklist:play', { detail: { queue, startIndex: 1 } }))

    document.querySelector('.player_play').click()
    expect(mockSetQueue).toHaveBeenCalledTimes(1)
    expect(mockSetQueue).toHaveBeenCalledWith(queue, { startIndex: 1, autoplay: true })
    expect(mockToggle).toHaveBeenCalledTimes(1)
  })
})
