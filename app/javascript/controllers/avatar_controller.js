import { Controller } from "@hotwired/stimulus"

// Live-previews a chosen avatar image before the profile form is submitted, so
// the user sees what they picked without a round-trip. When the account has no
// avatar yet, an initials fallback is shown instead and hidden once a file is
// chosen.
export default class extends Controller {
  static targets = ["input", "image", "fallback"]

  preview() {
    const file = this.inputTarget.files[0]
    if (!file) return
    this.imageTarget.src = URL.createObjectURL(file)
    this.imageTarget.classList.remove("hidden")
    if (this.hasFallbackTarget) this.fallbackTarget.classList.add("hidden")
  }

  // The saved avatar failed to load (e.g. its blob file is missing). Hide the
  // broken image and reveal the initials fallback so the user never sees a broken
  // image. Also covers a cached 404 that errored before this controller connected.
  imageTargetConnected(img) {
    if (img.getAttribute("src") && img.complete && img.naturalWidth === 0) this.broken()
  }

  broken() {
    this.imageTarget.classList.add("hidden")
    if (this.hasFallbackTarget) this.fallbackTarget.classList.remove("hidden")
  }
}
