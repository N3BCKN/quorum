import { Controller } from "@hotwired/stimulus"

// Reveals an invite-code field and navigates to the existing /join/:token
// redemption flow. No new route — reuses the slice-1 redemption path.
export default class extends Controller {
  static targets = ["form", "code"]

  reveal() {
    this.formTarget.classList.toggle("hidden")
    if (!this.formTarget.classList.contains("hidden")) this.codeTarget.focus()
  }

  go() {
    const code = this.codeTarget.value.trim()
    if (code) window.location = `/join/${encodeURIComponent(code)}`
  }
}
