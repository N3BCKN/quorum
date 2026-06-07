import { Controller } from "@hotwired/stimulus"

// Copies the source field's value to the clipboard and briefly confirms.
// Usage: data-controller="clipboard" with a [data-clipboard-target="source"]
// input and a button action="clipboard#copy".
export default class extends Controller {
  static targets = ["source", "button"]

  async copy() {
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
    } catch {
      this.sourceTarget.select()
      document.execCommand("copy")
    }

    if (!this.hasButtonTarget) return
    const original = this.buttonTarget.textContent
    this.buttonTarget.textContent = "Copied"
    setTimeout(() => { this.buttonTarget.textContent = original }, 1500)
  }
}
