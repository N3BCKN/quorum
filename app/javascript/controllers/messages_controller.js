import { Controller } from "@hotwired/stimulus"

// The message timeline. Pins to the bottom on load and when a new message is
// appended (own send), and lazily loads older history (keyset cursor) when the
// top sentinel scrolls into view — preserving scroll position across the splice.
export default class extends Controller {
  static targets = ["sentinel"]

  connect() {
    this.loading = false
    // Deep link into history (search result): land ON the anchored message and
    // flash it, instead of pinning to the bottom. Otherwise behave as normal.
    if (!this.scrollToAnchor()) this.scrollToBottom()
    // Keep pinned to bottom when our own sent message is appended at the end.
    this.observer = new MutationObserver(() => {
      if (this.nearBottom()) this.scrollToBottom()
    })
    this.observer.observe(this.element, { childList: true, subtree: true })
  }

  // Scroll to and briefly highlight the anchored message when arriving via a deep
  // link. The anchored window ENDS at the target (it's the newest row), so landing
  // on it leaves us near the bottom — the top "load older" sentinel stays off-screen.
  // Returns false when there's no (resolvable) anchor so connect() falls back to the
  // usual scroll-to-bottom.
  scrollToAnchor() {
    const anchorId = this.element.dataset.anchorId
    if (!anchorId) return false
    const target = this.element.querySelector(`#${anchorId}`)
    if (!target) return false

    // Position SYNCHRONOUSLY first: if we left the container at scrollTop 0, the top
    // sentinel would be in view and fire loadOlder(), whose scroll correction would
    // yank the target off-screen. `anchoring` suppresses that until we've settled.
    this.anchoring = true
    this.recenter(target)
    // Re-assert once layout is final (scrollHeight isn't settled on connect()).
    requestAnimationFrame(() => this.recenter(target))

    // Attachment images above the target load LATE and shift it down (layout shift),
    // so re-center as each in-container image settles. Avatars reserve their box
    // (w-10/h-10) and don't shift. Release `anchoring` once they're done (or after a
    // fallback timeout, in case an image never fires).
    const pending = Array.from(this.element.querySelectorAll("img")).filter((img) => !img.complete)
    let remaining = pending.length
    const settle = () => {
      this.recenter(target)
      if (--remaining <= 0) this.anchoring = false
    }
    pending.forEach((img) => {
      img.addEventListener("load", settle, { once: true })
      img.addEventListener("error", settle, { once: true })
    })
    this.anchorTimer = setTimeout(() => { this.recenter(target); this.anchoring = false }, 1200)
    if (remaining === 0) this.anchoring = false

    target.classList.add("message-flash")
    setTimeout(() => target.classList.remove("message-flash"), 2000)
    return true
  }

  // Center `target` WITHIN this scroll container. `scrollIntoView({block:"center"})`
  // mis-centers here because the container is a nested overflow (the outer wrapper is
  // overflow-hidden), so compute scrollTop against the container's own box. The
  // browser clamps it, so a near-bottom anchor lands visible near the bottom.
  recenter(target) {
    const targetRect = target.getBoundingClientRect()
    const containerRect = this.element.getBoundingClientRect()
    this.element.scrollTop +=
      (targetRect.top - containerRect.top) - (this.element.clientHeight / 2) + (target.offsetHeight / 2)
  }

  disconnect() {
    if (this.observer) this.observer.disconnect()
    if (this.io) this.io.disconnect()
    if (this.anchorTimer) clearTimeout(this.anchorTimer)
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
    // `anchoring`: ignore the sentinel until a deep-link jump has settled, so its
    // scroll correction doesn't fight the anchor positioning.
    if (this.loading || this.anchoring) return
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
