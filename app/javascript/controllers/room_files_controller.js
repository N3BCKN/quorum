import { Controller } from "@hotwired/stimulus"

// Lazy "load more" for the Files & resources grid. Watches a bottom sentinel
// (rendered only while older attachments remain); when it scrolls into view, fetches
// the next older keyset page and appends the tiles. Mirrors the messages timeline
// loader, minus the scroll-position correction — this grid grows downward, so the
// viewport stays put.
export default class extends Controller {
  static targets = ["sentinel"]

  sentinelTargetConnected(el) {
    this.io = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) this.loadMore(el)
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

  disconnect() {
    if (this.io) this.io.disconnect()
  }

  async loadMore(el) {
    if (this.loading) return
    this.loading = true

    const url = new URL(el.dataset.url, window.location.origin)
    url.searchParams.set("before_time", el.dataset.beforeTime)
    url.searchParams.set("before_id", el.dataset.beforeId)
    if (el.dataset.type) url.searchParams.set("type", el.dataset.type)

    try {
      const response = await fetch(url, {
        headers: { Accept: "text/vnd.turbo-stream.html" },
      })
      if (response.ok) window.Turbo.renderStreamMessage(await response.text())
    } finally {
      this.loading = false
    }
  }
}
