import { Controller } from "@hotwired/stimulus"

// Message search surface. Debounces typing and submits the form (a GET that
// navigates the "search_results" Turbo Frame, replacing the result list), and
// lazily loads the next keyset page when the cursor sentinel scrolls into view —
// modeled on mention_controller (debounce) + messages_controller (sentinel fetch).
export default class extends Controller {
  static targets = ["form", "sentinel"]

  connect() {
    this.loading = false
  }

  disconnect() {
    if (this.debounce) clearTimeout(this.debounce)
    if (this.io) this.io.disconnect()
  }

  // Debounced live search: re-submit the form (frame navigation) ~120ms after the
  // last keystroke, so we don't fire a query per character.
  input() {
    if (this.debounce) clearTimeout(this.debounce)
    this.debounce = setTimeout(() => this.formTarget.requestSubmit(), 120)
  }

  // The sentinel is rendered only while older results remain. Watch it; when it
  // enters the viewport, append the next page.
  sentinelTargetConnected(el) {
    this.io = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) this.loadMore(el)
      }
    })
    this.io.observe(el)
  }

  sentinelTargetDisconnected() {
    if (this.io) {
      this.io.disconnect()
      this.io = null
    }
  }

  async loadMore(el) {
    if (this.loading) return
    this.loading = true

    const url = new URL(el.dataset.url, window.location.origin)
    url.searchParams.set("q", el.dataset.query)
    url.searchParams.set("before_time", el.dataset.beforeTime)
    url.searchParams.set("before_id", el.dataset.beforeId)
    // Keep the next page inside the active scope (this room/conversation vs everywhere).
    if (el.dataset.scope) url.searchParams.set("scope", el.dataset.scope)
    if (el.dataset.roomId) url.searchParams.set("room_id", el.dataset.roomId)
    if (el.dataset.conversationId) url.searchParams.set("conversation_id", el.dataset.conversationId)

    try {
      const response = await fetch(url, {
        headers: { Accept: "text/vnd.turbo-stream.html" },
      })
      if (response.ok) {
        const html = await response.text()
        window.Turbo.renderStreamMessage(html)
      }
    } finally {
      this.loading = false
    }
  }
}
