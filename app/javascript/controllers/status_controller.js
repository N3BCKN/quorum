import { Controller } from "@hotwired/stimulus"

// Persists the user-set account status (online/away/dnd/offline) from the account
// dropdown without leaving the page. Posts to settings/profile via fetch — the
// controller there redirects, which we deliberately ignore — and recolors the
// avatar status dot client-side. No backend change: reuses the existing :status param.
export default class extends Controller {
  static targets = ["dot"]
  static values = { url: String }

  static DOT_CLASSES = {
    online: "bg-online",
    away: "bg-away",
    dnd: "bg-dnd",
    offline: "bg-text-dark-2/40",
  }

  async change(event) {
    const status = event.target.value
    const token = document.querySelector('meta[name="csrf-token"]')?.content

    const body = new FormData()
    body.append("account[status]", status)

    await fetch(this.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": token, Accept: "text/html" },
      body,
      redirect: "manual",
    })

    this.updateDot(status)
  }

  updateDot(status) {
    if (!this.hasDotTarget) return
    this.dotTarget.classList.remove(...Object.values(this.constructor.DOT_CLASSES))
    this.dotTarget.classList.add(this.constructor.DOT_CLASSES[status] || this.constructor.DOT_CLASSES.offline)
  }
}
