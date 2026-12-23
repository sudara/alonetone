import { Controller } from '@hotwired/stimulus'

export default class extends Controller {
  static targets = ['source', 'button']

  connect() {
    this.label = this.buttonTarget.textContent
  }

  select() {
    this.sourceTarget.select()
  }

  // The clipboard API needs https and permission. Without it the code stays selected to copy by hand.
  async copy() {
    this.select()
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
      this.buttonTarget.textContent = 'Copied!'
    } catch {
      this.buttonTarget.textContent = 'Selected, now copy it'
    }
    setTimeout(() => { this.buttonTarget.textContent = this.label }, 2000)
  }
}
