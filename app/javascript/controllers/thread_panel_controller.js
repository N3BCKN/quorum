import { Controller } from "@hotwired/stimulus"

// Opens/closes the slide-in "Thread" side panel. Unlike pinned_panel_controller (one
// fixed src), a thread loads a DIFFERENT root each time, so open(event) reads the clicked
// indicator's `url` param and sets it as the frame src on EVERY open — switching from one
// thread to another re-fetches. The panel body is a lazy turbo-frame (room_threads#show).
// The controller wraps both the timeline (whose indicators trigger open) and the panel so
// a close button inside the replaceable frame can still reach it.
export default class extends Controller {
  static targets = ["panel", "frame", "backdrop"]

  // Triggered from a message's "N replies" indicator: data-thread-panel-url-param carries
  // the thread show path for THAT root.
  open(event) {
    const url = event.params.url
    if (url) this.frameTarget.setAttribute("src", url)
    this.panelTarget.classList.remove("hidden")
    this.backdropTarget?.classList.remove("hidden")
  }

  close() {
    this.panelTarget.classList.add("hidden")
    this.backdropTarget?.classList.add("hidden")
  }
}
