import { Controller } from "@hotwired/stimulus"

// Per-device color theme picker (Settings → Appearance). Clicking a card only
// PREVIEWS the theme — it flips `data-theme` on <html> live so the user sees the
// real look, but nothing is persisted until they submit "Save changes" (a real
// PATCH that writes the cookie server-side and confirms with a flash).
//
// Because Turbo replaces <body> but not <html>, an unsaved preview would otherwise
// leak to other pages. So on disconnect (navigating away without saving) we revert
// <html> to the saved theme. `markSaving` suppresses that on an intentional submit.
export default class extends Controller {
  static targets = ["card", "hint"]
  static values = { saved: String }

  connect() {
    this.saving = false
    this.previewed = this.savedValue
  }

  select(event) {
    const theme = event.params.theme
    this.previewed = theme
    document.documentElement.dataset.theme = theme
    this.refresh(theme)
    this.toggleHint(theme !== this.savedValue)
  }

  markSaving() {
    this.saving = true
  }

  disconnect() {
    if (!this.saving && this.previewed !== this.savedValue) {
      document.documentElement.dataset.theme = this.savedValue
    }
  }

  // The "unsaved preview" hint is only relevant while the preview differs from
  // what's actually saved.
  toggleHint(show) {
    if (this.hasHintTarget) this.hintTarget.classList.toggle("hidden", !show)
  }

  // Move the selected styling (accent border + ring + check) to the active card.
  refresh(active) {
    this.cardTargets.forEach((card) => {
      const isActive = card.dataset.themeName === active
      card.classList.toggle("border-accent", isActive)
      card.classList.toggle("ring-2", isActive)
      card.classList.toggle("ring-accent/15", isActive)
      card.classList.toggle("border-border", !isActive)
      card.classList.toggle("hover:border-text-2/40", !isActive)

      const label = card.querySelector("[data-role='label']")
      if (label) {
        label.classList.toggle("text-text", isActive)
        label.classList.toggle("font-semibold", isActive)
        label.classList.toggle("text-text-2", !isActive)
      }

      const check = card.querySelector("[data-role='check']")
      if (check) check.classList.toggle("hidden", !isActive)
    })
  }
}
