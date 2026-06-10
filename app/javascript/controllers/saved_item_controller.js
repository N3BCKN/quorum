import { Controller } from "@hotwired/stimulus"

// Inline "remove from saved" on a row of the global Saved view. Hits the SAME
// private-bookmark endpoint as the message toolbar (DELETE the save), then drops the
// card so the list reflects the change without a reload. Additive — it does not touch
// message_actions_controller / the toolbar's toggleSave. If the last card is removed,
// reveal the empty state.
export default class extends Controller {
  static values = { url: String }

  async unsave() {
    const response = await fetch(this.urlValue, {
      method: "DELETE",
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "text/plain" }
    })
    if (!response.ok) return // leave the card in place; the server rejected it

    const list = this.element.parentElement
    this.element.remove()

    // Last one gone → swap the list for the empty state (sibling marked data-saved-empty).
    if (list && !list.querySelector("[data-controller~='saved-item']")) {
      list.classList.add("hidden")
      const empty = list.parentElement?.querySelector("[data-saved-empty]")
      if (empty) {
        empty.classList.remove("hidden")
        empty.classList.add("flex")
      }
    }
  }

  get csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }
}
