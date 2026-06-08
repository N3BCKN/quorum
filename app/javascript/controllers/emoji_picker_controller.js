import { Controller } from "@hotwired/stimulus"

// The curated reaction emoji popover (Reaction::EMOJI). Toggles a
// [data-emoji-picker-target="panel"] and closes on pick, outside click, or
// Escape. The emoji buttons inside POST the toggle via reaction_bar_controller
// (fetch) — this controller only manages visibility + keeping the panel on-screen
// (not a full searchable picker; that's the composer's job in a later slice).
//
// Default CSS opens the panel above-left of the bar. On open we measure it and,
// if it would spill past the viewport's right edge or top (e.g. a right-aligned
// DM bubble, or a message near a sticky header on mobile), flip the anchor with
// inline styles. Inline styles avoid depending on Tailwind scanning JS-toggled
// class names.
export default class extends Controller {
  static targets = ["panel"]

  connect() {
    this.closeOnOutsideClick = this.closeOnOutsideClick.bind(this)
    this.closeOnEscape = this.closeOnEscape.bind(this)
    document.addEventListener("click", this.closeOnOutsideClick)
    document.addEventListener("keydown", this.closeOnEscape)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
    document.removeEventListener("keydown", this.closeOnEscape)
  }

  toggle(event) {
    event.preventDefault()
    if (this.panelTarget.classList.contains("hidden")) {
      this.open()
    } else {
      this.close()
    }
  }

  open() {
    const panel = this.panelTarget
    this.resetPosition()
    panel.classList.remove("hidden")

    const margin = 8
    const rect = panel.getBoundingClientRect()
    // Spills past the right edge → anchor to the bar's right instead of its left.
    if (rect.right > window.innerWidth - margin) {
      panel.style.left = "auto"
      panel.style.right = "0"
    }
    // Not enough room above → drop below the bar instead.
    if (rect.top < margin) {
      panel.style.bottom = "auto"
      panel.style.top = "100%"
      panel.style.marginBottom = "0"
      panel.style.marginTop = "0.375rem"
    }
  }

  // Picking an emoji submits its toggle (reaction_bar#toggle); just close.
  pick() {
    this.close()
  }

  close() {
    this.panelTarget.classList.add("hidden")
    this.resetPosition()
  }

  // Clear any inline overrides so the default Tailwind classes (above-left) apply.
  resetPosition() {
    const s = this.panelTarget.style
    s.left = s.right = s.top = s.bottom = s.marginTop = s.marginBottom = ""
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }
}
