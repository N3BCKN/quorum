import { Controller } from "@hotwired/stimulus"

// Auto-dismisses a flash toast a few seconds after it appears. A fresh element
// carrying this controller is rendered on every flash — the initial page load and
// the turbo_stream.update "flash" a slash command returns — so connect() re-arms
// the timer each time.
export default class extends Controller {
  static values = { delay: { type: Number, default: 4000 } }

  connect() {
    this.timer = setTimeout(() => this.dismiss(), this.delayValue)
  }

  disconnect() {
    if (this.timer) clearTimeout(this.timer)
  }

  dismiss() {
    this.element.style.transition = "opacity .3s"
    this.element.style.opacity = "0"
    setTimeout(() => this.element.remove(), 300)
  }
}
