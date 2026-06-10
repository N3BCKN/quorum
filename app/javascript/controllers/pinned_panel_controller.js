import { Controller } from "@hotwired/stimulus"

// Opens/closes the shared "Pinned messages" side panel. The panel body is a lazy
// turbo-frame: its contents are fetched the first time the panel opens, and reloaded
// on every subsequent open so it reflects pins added/removed since (the live timeline
// underneath already updates via BroadcastPinJob; this keeps the panel a fresh
// snapshot without its own stream). The controller wraps BOTH the header trigger and
// the panel so a close button inside the (replaceable) frame can still reach it.
export default class extends Controller {
  static targets = ["panel", "frame", "backdrop"]

  toggle() {
    this.isOpen ? this.close() : this.open()
  }

  open() {
    this.panelTarget.classList.remove("hidden")
    this.backdropTarget?.classList.remove("hidden")
    if (this.hasFrameTarget) {
      if (this.frameTarget.getAttribute("src")) this.frameTarget.reload()
      else this.frameTarget.setAttribute("src", this.frameTarget.dataset.src)
    }
  }

  close() {
    this.panelTarget.classList.add("hidden")
    this.backdropTarget?.classList.add("hidden")
  }

  get isOpen() {
    return !this.panelTarget.classList.contains("hidden")
  }
}
