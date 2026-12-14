import { Controller } from '@hotwired/stimulus'

const STORAGE_KEY = 'forumTopicsSeenAt'
const DAY = 24 * 60 * 60 * 1000

export default class extends Controller {
  static targets = ['topic']

  connect() {
    const seenAt = this.seenAt() || Date.now() - DAY
    this.topicTargets.forEach((topic) => {
      topic.classList.toggle('new', this.lastPostedAt(topic) > seenAt)
    })

    this.observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) this.markSeen()
    }, { threshold: 0.5 })
    this.observer.observe(this.element)
  }

  disconnect() {
    this.observer.disconnect()
  }

  markSeen() {
    const times = this.topicTargets.map((topic) => this.lastPostedAt(topic)).filter(Number.isFinite)
    localStorage.setItem(STORAGE_KEY, Math.max(this.seenAt(), ...times))
    this.observer.disconnect()
  }

  seenAt() {
    return Number(localStorage.getItem(STORAGE_KEY))
  }

  lastPostedAt(topic) {
    return Date.parse(topic.dataset.lastPostedAt)
  }
}
