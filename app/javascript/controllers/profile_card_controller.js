import { Controller } from "@hotwired/stimulus"

// Click a person (member row / message author) → fetch their profile hovercard
// fragment from AccountsController#card and show it in a floating popover next to
// the trigger. The card is loaded on click (never pre-rendered per row) and is
// authorized server-side. Closes on outside click, Escape, or scroll.
// Usage: put data-controller="profile-card" on a container, and on each trigger:
//   data-action="click->profile-card#open"
//   data-profile-card-url-param="/accounts/42/card?channel_id=3"
export default class extends Controller {
  connect() {
    this.popover = null
    this.closeOnOutsideClick = this.closeOnOutsideClick.bind(this)
    this.closeOnEscape = this.closeOnEscape.bind(this)
    document.addEventListener("click", this.closeOnOutsideClick)
    document.addEventListener("keydown", this.closeOnEscape)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
    document.removeEventListener("keydown", this.closeOnEscape)
    this.close()
  }

  async open(event) {
    event.preventDefault()
    const url = event.params.url
    if (!url) return

    const trigger = event.currentTarget
    this.close()

    let html
    try {
      const response = await fetch(url, { headers: { Accept: "text/html" } })
      if (!response.ok) return
      html = await response.text()
    } catch {
      return
    }

    const popover = document.createElement("div")
    popover.className = "fixed z-[70]"
    popover.dataset.profileCardPopover = "true"
    popover.innerHTML = html
    document.body.appendChild(popover)
    this.popover = popover
    this.position(trigger, popover)
  }

  // Anchor under the trigger, clamped to the viewport (card is 288px / w-72).
  position(trigger, popover) {
    const rect = trigger.getBoundingClientRect()
    const width = popover.offsetWidth || 288
    const height = popover.offsetHeight || 0
    const margin = 8

    let left = rect.left
    if (left + width + margin > window.innerWidth) {
      left = window.innerWidth - width - margin
    }
    left = Math.max(margin, left)

    let top = rect.bottom + 6
    if (top + height + margin > window.innerHeight) {
      top = Math.max(margin, rect.top - height - 6)
    }

    popover.style.left = `${left}px`
    popover.style.top = `${top}px`
  }

  close() {
    if (this.popover) {
      this.popover.remove()
      this.popover = null
    }
  }

  closeOnOutsideClick(event) {
    if (this.popover && !this.popover.contains(event.target)) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }
}
