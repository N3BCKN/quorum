import { Controller } from "@hotwired/stimulus"

// Toggles a password field between hidden and visible.
// Usage: data-controller="password-visibility" with a
// [data-password-visibility-target="input"] field and a button
// action="password-visibility#toggle".
export default class extends Controller {
  static targets = ["input"]

  toggle() {
    this.inputTarget.type = this.inputTarget.type === "password" ? "text" : "password"
  }
}
