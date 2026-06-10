import { Controller } from "@hotwired/stimulus"

// Opens/closes the "See all members" panel from the channel details panel. Uses a
// native <dialog> (showModal/close) rather than a fixed-position aside: the dialog
// renders in the top layer, so it escapes the details panel's CSS transform (which
// would otherwise clip a position:fixed child). Escape + focus trap come free; we
// add backdrop-click close. The body is a lazy turbo-frame, fetched on first open
// and reloaded on each later open so presence ordering reflects who's connected now.
export default class extends Controller {
  static targets = ["dialog", "frame"]

  open() {
    this.dialogTarget.showModal()
    if (this.hasFrameTarget) {
      if (this.frameTarget.getAttribute("src")) this.frameTarget.reload()
      else this.frameTarget.setAttribute("src", this.frameTarget.dataset.src)
    }
  }

  close() {
    this.dialogTarget.close()
  }

  // A click on the <dialog> element itself (the backdrop area outside the sheet)
  // closes it; inner clicks are absorbed by the sheet.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
