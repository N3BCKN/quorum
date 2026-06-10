import { Controller } from "@hotwired/stimulus"

// Live-previews a chosen banner image before the profile form is submitted, so
// the user sees the cover they picked without a round-trip. With no banner yet the
// gradient (.cover) shows through; the preview image reveals once a file is chosen.
// Mirrors avatar_controller, minus the initials fallback (a banner has none).
export default class extends Controller {
  static targets = ["input", "image"]

  preview() {
    const file = this.inputTarget.files[0]
    if (!file) return
    this.imageTarget.src = URL.createObjectURL(file)
    this.imageTarget.classList.remove("hidden")
  }

  // The saved banner failed to load (e.g. its blob file is missing). Hide the
  // broken image so the .cover gradient shows through instead.
  imageTargetConnected(img) {
    if (img.getAttribute("src") && img.complete && img.naturalWidth === 0) this.broken()
  }

  broken() {
    this.imageTarget.classList.add("hidden")
  }
}
