import { Controller } from "@hotwired/stimulus"

// Opens/closes the "All my channels" dialog from the rail. Native <dialog>
// (showModal/close) so it renders in the top layer and escapes the rail's
// stacking context; Escape + focus trap come free, we add backdrop-click close.
// The body is a lazy turbo-frame, fetched on first open and reloaded on each later
// open so the favorites-first order reflects toggles made in a previous session.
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

  // A click on the <dialog> element itself (the backdrop) closes it; clicks inside
  // the sheet are absorbed by the sheet's own elements.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
