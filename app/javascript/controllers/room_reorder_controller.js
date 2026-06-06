import { Controller } from "@hotwired/stimulus"

// Drag-and-drop reordering of the sidebar room list (admins only). Reorders the
// DOM optimistically, then PATCHes the new order to the reorder endpoint.
export default class extends Controller {
  static targets = ["item"]
  static values = { url: String }

  dragstart(event) {
    this.dragged = event.currentTarget
    event.dataTransfer.effectAllowed = "move"
    requestAnimationFrame(() => this.dragged.classList.add("room-dragging"))
  }

  dragover(event) {
    event.preventDefault()
    const target = event.currentTarget
    if (!this.dragged || target === this.dragged) return

    const rect = target.getBoundingClientRect()
    const after = (event.clientY - rect.top) / rect.height > 0.5
    this.element.insertBefore(this.dragged, after ? target.nextSibling : target)
  }

  drop(event) {
    event.preventDefault()
  }

  dragend() {
    if (this.dragged) this.dragged.classList.remove("room-dragging")
    this.dragged = null
    this.save()
  }

  save() {
    const token = document.querySelector("meta[name='csrf-token']")?.content
    const body = new URLSearchParams()
    this.itemTargets.forEach((el) => body.append("room_ids[]", el.dataset.roomId))

    fetch(this.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": token, Accept: "application/json" },
      body
    })
  }
}
