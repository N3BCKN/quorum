import { Controller } from "@hotwired/stimulus"

// Submits the controller's form when an input changes (e.g. the member role
// <select>), so a rank change applies without a separate "Save" click. Keeps
// interactivity in Stimulus rather than inline JS.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
