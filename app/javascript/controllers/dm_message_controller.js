import { Controller } from "@hotwired/stimulus"

// Aligns a DM bubble as outgoing (own) or incoming based on the viewer, read from
// the nearest [data-dm-viewer] ancestor (the message list). Keeping the rendered
// component viewer-agnostic lets one broadcast fragment (DM-2) be correct for both
// participants — only the CSS class differs per viewer, applied here.
export default class extends Controller {
  static values = { authorId: Number }

  connect() {
    const host = this.element.closest("[data-dm-viewer]")
    if (!host) return
    if (Number(host.dataset.dmViewer) === this.authorIdValue) {
      this.element.classList.add("dm-own")
    }
  }
}
