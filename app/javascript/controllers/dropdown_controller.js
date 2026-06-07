import { Controller } from "@hotwired/stimulus"

// A small popover menu. Toggles a [data-dropdown-target="menu"] element and
// closes it on outside click or Escape.
// Usage: data-controller="dropdown" with a button action="dropdown#toggle" and
// the menu element data-dropdown-target="menu" (hidden by default).
export default class extends Controller {
  static targets = ["menu"]

  connect() {
    this.closeOnOutsideClick = this.closeOnOutsideClick.bind(this)
    document.addEventListener("click", this.closeOnOutsideClick)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
  }

  toggle(event) {
    event.preventDefault()
    this.menuTarget.classList.toggle("hidden")
  }

  close() {
    this.menuTarget.classList.add("hidden")
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
