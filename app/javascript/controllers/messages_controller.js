import { Controller } from "@hotwired/stimulus"

// The message timeline. Pins to the bottom on load and when a new message is
// appended (own send), and lazily loads older history (keyset cursor) when the
// top sentinel scrolls into view — preserving scroll position across the splice.
export default class extends Controller {
  static targets = ["sentinel"]

  connect() {
    this.loading = false
    this.scrollToBottom()
    // Keep pinned to bottom when our own sent message is appended at the end.
    this.observer = new MutationObserver(() => {
      if (this.nearBottom()) this.scrollToBottom()
    })
    this.observer.observe(this.element, { childList: true, subtree: true })
  }

  disconnect() {
    if (this.observer) this.observer.disconnect()
    if (this.io) this.io.disconnect()
  }

  // A sentinel is rendered only while older history remains. Watch it; when it
  // enters the viewport, fetch the next older page.
  sentinelTargetConnected(el) {
    this.io = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) this.loadOlder(el)
      }
    }, { root: this.element })
    this.io.observe(el)
  }

  sentinelTargetDisconnected() {
    if (this.io) {
      this.io.disconnect()
      this.io = null
    }
  }

  async loadOlder(el) {
    if (this.loading) return
    this.loading = true

    const url = new URL(el.dataset.url, window.location.origin)
    url.searchParams.set("before_time", el.dataset.beforeTime)
    url.searchParams.set("before_id", el.dataset.beforeId)

    const previousHeight = this.element.scrollHeight
    try {
      const response = await fetch(url, {
        headers: { Accept: "text/vnd.turbo-stream.html" },
      })
      if (response.ok) {
        const html = await response.text()
        window.Turbo.renderStreamMessage(html)
        // Preserve the viewport: keep the same content under the user's eyes.
        this.element.scrollTop += this.element.scrollHeight - previousHeight
      }
    } finally {
      this.loading = false
    }
  }

  nearBottom() {
    const { scrollTop, scrollHeight, clientHeight } = this.element
    return scrollHeight - (scrollTop + clientHeight) < 120
  }

  scrollToBottom() {
    this.element.scrollTop = this.element.scrollHeight
  }
}
