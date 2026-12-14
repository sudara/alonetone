import { Application } from '@hotwired/stimulus'
import ForumTopicsController from 'controllers/forum_topics_controller'

const tick = () => new Promise((resolve) => setTimeout(resolve, 0))
const HOUR = 60 * 60 * 1000

let application
let scrollIntoView

beforeEach(() => {
  global.IntersectionObserver = class {
    constructor(callback) { scrollIntoView = () => callback([{ isIntersecting: true }]) }
    observe() {}
    disconnect() {}
  }
})

afterEach(() => {
  if (application) application.stop()
  document.body.innerHTML = ''
  localStorage.clear()
})

const start = async (...lastPostedAts) => {
  const topics = lastPostedAts.map((at) =>
    `<li data-forum-topics-target="topic" data-last-posted-at="${new Date(at).toISOString()}"></li>`)
  document.body.innerHTML = `<ul data-controller="forum-topics">${topics.join('')}</ul>`
  application = Application.start()
  application.register('forum-topics', ForumTopicsController)
  await tick()
}

const newFlags = () => [...document.querySelectorAll('li')].map((li) => li.classList.contains('new'))
const seenAt = () => Number(localStorage.getItem('forumTopicsSeenAt'))

describe('forum-topics', () => {
  it('marks topics with posts since the footer was last seen', async () => {
    localStorage.setItem('forumTopicsSeenAt', Date.now() - 2 * HOUR)
    await start(Date.now() - HOUR, Date.now() - 3 * HOUR)
    expect(newFlags()).toEqual([true, false])
  })

  it('marks posts from the last day as new on a first visit', async () => {
    await start(Date.now() - HOUR, Date.now() - 25 * HOUR)
    expect(newFlags()).toEqual([true, false])
  })

  it('remembers the newest post once the topics scroll into view, and keeps the marks on this page', async () => {
    const newest = Date.now() - HOUR
    await start(Date.now() - 25 * HOUR, newest)
    expect(seenAt()).toEqual(0)
    scrollIntoView()
    expect(seenAt()).toEqual(newest)
    expect(newFlags()).toEqual([false, true])
  })

  it('does not move the seen time back when an older list shows', async () => {
    const seen = Date.now() - HOUR
    localStorage.setItem('forumTopicsSeenAt', seen)
    await start(Date.now() - 3 * HOUR)
    scrollIntoView()
    expect(seenAt()).toEqual(seen)
  })
})
