import { Controller } from "@hotwired/stimulus"

// Opens the in-context search modal over the current room/conversation without
// leaving it. Uses a native <dialog> (showModal/close) for the focus trap and
// Escape handling; we add backdrop-click-to-close and focus the search input.
export default class extends Controller {
  static targets = ["dialog"]

  open() {
    this.dialogTarget.showModal()
    const input = this.dialogTarget.querySelector("input[type=search]")
    if (input) input.focus()
  }

  close() {
    this.dialogTarget.close()
  }

  // Native <dialog> backdrop is the dialog element itself; a click landing on it
  // (outside the inner panel) closes. Inner clicks are stopped by the panel.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.dialogTarget.close()
  }
}
