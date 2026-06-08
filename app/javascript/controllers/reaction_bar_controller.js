import { Controller } from "@hotwired/stimulus"

// Two jobs, one element:
// 1. Per-viewer "mine" highlight. The rendered bar is viewer-agnostic (each pill
//    carries data-account-ids), so one broadcast fragment is correct for everyone;
//    on connect we add .reaction-mine to the pills the current viewer reacted
//    with. Same approach as dm_message_controller's .dm-own — Tailwind can't
//    express a runtime viewer comparison. Viewer id comes from the nearest
//    [data-viewer-id] ancestor (the message list container). Runs on first render
//    and again after every broadcast replace (the controller reconnects).
// 2. Toggle. A pill or picker button POSTs the emoji to the toggle endpoint via
//    fetch (same CSRF-from-meta pattern as room_reorder_controller) — far lighter
//    than a <form> per emoji. The UI updates from the broadcast, so we don't touch
//    the DOM here.
export default class extends Controller {
  static values = { url: String }

  connect() {
    const host = this.element.closest("[data-viewer-id]")
    if (!host) return
    this.viewerId = Number(host.dataset.viewerId)

    this.element.querySelectorAll("[data-account-ids]").forEach((pill) => {
      const ids = pill.dataset.accountIds.split(",").filter(Boolean).map(Number)
      if (ids.includes(this.viewerId)) pill.classList.add("reaction-mine")
    })
  }

  toggle(event) {
    const emoji = event.params.emoji
    if (!emoji) return

    const token = document.querySelector("meta[name='csrf-token']")?.content
    fetch(this.urlValue, {
      method: "POST",
      headers: { "X-CSRF-Token": token, Accept: "application/json" },
      body: new URLSearchParams({ emoji })
    })
  }
}
