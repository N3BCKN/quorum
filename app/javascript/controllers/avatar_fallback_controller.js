import { Controller } from "@hotwired/stimulus"

// Graceful avatar fallback. The avatar tile renders the initials underneath an
// overlaid <img>; if that image fails to load (e.g. the Active Storage blob file
// is missing and the serving controller 404s), remove the <img> so the initials
// show through instead of a broken-image icon. Covers both the async error and the
// already-failed case (a cached 404 that errored before this controller connected).
export default class extends Controller {
  static targets = ["image"]

  imageTargetConnected(img) {
    if (img.complete && img.naturalWidth === 0) img.remove()
  }

  hide(event) {
    event.target.remove()
  }
}
