import { Controller } from "@hotwired/stimulus"

// Makes a whole element act as a deep link to another page, while leaving real
// interactive children (buttons, links, inputs) working. Used by the Pinned panel:
// clicking a pinned message navigates to the original in the timeline (the same
// message_id deep-link the search results use → scroll + flash), but the row's own
// reaction / save / unpin buttons still handle their own clicks.
export default class extends Controller {
  static values = { url: String }

  go(event) {
    // Let genuine controls (and text selection on them) behave normally.
    if (event.target.closest("button, a, input, textarea, select")) return
    // Ignore a click that's really a text selection drag.
    if (window.getSelection && window.getSelection().toString()) return
    if (this.urlValue) Turbo.visit(this.urlValue)
  }
}
