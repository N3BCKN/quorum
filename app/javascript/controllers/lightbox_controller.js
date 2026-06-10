import { Controller } from "@hotwired/stimulus"

// In-page image lightbox. A single shared <dialog> lives in the shell layout,
// inside the controller scope, so every message-image button (rooms + DMs,
// including Turbo-Stream-appended ones) can open it without leaving the page.
// Uses a native <dialog> (showModal/close) so Escape and the focus trap come for
// free; we add backdrop-click and an X button to close. Modeled on
// search_modal_controller.
// Usage on each thumbnail:
//   data-action="click->lightbox#open"
//   data-lightbox-url-param="/messages/1/images/2?variant=display"
export default class extends Controller {
  static targets = ["dialog", "image"]

  open(event) {
    event.preventDefault()
    const url = event.params.url
    if (!url) return
    this.imageTarget.src = url
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
    this.imageTarget.removeAttribute("src")
  }

  // A click landing on the <dialog> itself (the backdrop area, outside the inner
  // image) closes it; clicks on the image are stopped by its own wrapper.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
