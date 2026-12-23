import { Controller } from '@hotwired/stimulus'

// Owns the playlist page's responsive layout (sidebar/credits sizing, cover vs
// track view). Playback lives in the persistent #player; this no longer touches
// the audio engine.
export default class extends Controller {
  static targets = ['credits', 'sidebar', 'content', 'cover', 'track', 'sidebarDownloads', 'smallCover']

  initialize() {
    this.resize()
  }

  coverTargetDisconnected() {
    this.element.style.paddingBottom = ''
  }

  coverTargetConnected() {
    this.sidebarDownloadsTarget.style.display = 'none'
    this.smallCoverTarget.style.display = 'none'
    document.body.classList.add('cover_view')
    this.resize();
  }

  trackTargetConnected() {
    this.sidebarDownloadsTarget.style.display = 'block'
    this.smallCoverTarget.style.display = 'block'
    document.body.classList.remove('cover_view')
    this.resize()
  }

  resize() {
    if (this.hasCoverTarget) {
      if (this.hasCreditsTarget) {
        this.alignCredits()
      }
      this.roundBottomRightCorner()
    }
  }

  alignCredits() {
    if (this.isTwoColumn()) {
      this.creditsTarget.style.width = `${this.contentTarget.clientWidth}px`
      this.element.style.paddingBottom = `${Math.max(0, this.offset())}px`
    } else {
      this.creditsTarget.style.width = '100%'
      this.element.style.paddingBottom = '0px'
    }
  }

  roundBottomRightCorner() {
    if (this.heightDifference() > 0) {
      this.sidebarTarget.classList.add('rounded_bottom_right_corner')
    } else {
      this.sidebarTarget.classList.remove('rounded_bottom_right_corner')
    }
  }

  isTwoColumn() {
    return window.getComputedStyle(this.creditsTarget).getPropertyValue('position') === 'absolute'
  }

  heightDifference() {
    return this.sidebarTarget.clientHeight - this.contentTarget.clientHeight
  }

  offset() {
    return this.creditsTarget.clientHeight - this.heightDifference() - this.freeSpaceBelow()
  }

  // the credits can hang into main's bottom padding, but only when nothing sits below this element
  freeSpaceBelow() {
    if (this.element.nextElementSibling?.offsetHeight) return 0
    const mainElement = document.getElementsByTagName('main')[0]
    return parseInt(window.getComputedStyle(mainElement).getPropertyValue('padding-bottom'), 10)
  }
}
