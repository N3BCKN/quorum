import { Controller } from "@hotwired/stimulus"

// Live workspace-catalog search. Debounces typing and re-submits the form (a GET
// that navigates the "catalog_results" Turbo Frame), replacing the Popular list
// with substring results — and back to Popular when the box is cleared. No Enter,
// no page reload. Mirrors search_controller's debounce (message search).
export default class extends Controller {
  static targets = ["form"]

  disconnect() {
    if (this.debounce) clearTimeout(this.debounce)
  }

  input() {
    if (this.debounce) clearTimeout(this.debounce)
    this.debounce = setTimeout(() => this.formTarget.requestSubmit(), 250)
  }
}
