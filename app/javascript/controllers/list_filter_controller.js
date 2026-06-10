import { Controller } from "@hotwired/stimulus"

// Generic in-place, client-side list filter. As you type in the bound input, rows
// whose data-filter-text doesn't contain the (lowercased) query are hidden. No
// fetch, no navigation — it only narrows what's already rendered.
// Usage:
//   data-controller="list-filter"
//   <input data-action="input->list-filter#filter">
//   <row data-list-filter-target="item" data-filter-text="<lowercased searchable text>">
// Optional empty-state element: data-list-filter-target="empty" (shown when no
// item matches).
export default class extends Controller {
  static targets = ["item", "empty"]

  filter(event) {
    const query = event.target.value.trim().toLowerCase()
    let visible = 0

    this.itemTargets.forEach((item) => {
      const match = !query || (item.dataset.filterText || "").includes(query)
      item.classList.toggle("hidden", !match)
      if (match) visible++
    })

    if (this.hasEmptyTarget) this.emptyTarget.classList.toggle("hidden", visible > 0)
  }
}
