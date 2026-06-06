import { Controller } from "@hotwired/stimulus"

// Toggles the off-canvas nav (rail + room sidebar) and the details panel on
// mobile. Replaces the template's inline onclick handlers.
export default class extends Controller {
  static targets = ["nav", "backdrop", "details"]

  open() {
    if (this.hasNavTarget) this.navTarget.classList.remove("-translate-x-full")
    this.showBackdrop()
  }

  openDetails() {
    if (this.hasDetailsTarget) this.detailsTarget.classList.remove("translate-x-full")
    this.showBackdrop()
  }

  close() {
    if (this.hasNavTarget) this.navTarget.classList.add("-translate-x-full")
    if (this.hasDetailsTarget) this.detailsTarget.classList.add("translate-x-full")
    if (this.hasBackdropTarget) this.backdropTarget.classList.add("hidden")
  }

  showBackdrop() {
    if (this.hasBackdropTarget) this.backdropTarget.classList.remove("hidden")
  }
}
