import { Controller } from "@hotwired/stimulus"
import { EMOJI_GROUPS } from "emoji_data"

// Composer emoji picker (slice R-3): inserts an emoji into the message BODY
// textarea at the caret. This is the RICH insert picker and is entirely separate
// from the R-1 reaction bar (emoji_picker_controller / reaction_bar_controller),
// which toggles a Reaction model on a message — different controller name,
// different DOM home (composer toolbar), no shared state or dataset.
//
// The panel renders lazily on first open (~1900 emoji), grouped by category with a
// jump-to-category tab row and a local keyword search (no fetch). Popover visibility,
// viewport flip, and outside-click/Escape mirror emoji_picker_controller; caret
// insertion mirrors mention_controller (splice value → setSelectionRange → dispatch
// "input" so the composer auto-resizes).
export default class extends Controller {
  static targets = ["panel", "grid", "search", "tabs"]

  connect() {
    this.rendered = false
    this.closeOnOutsideClick = this.closeOnOutsideClick.bind(this)
    this.closeOnEscape = this.closeOnEscape.bind(this)
    document.addEventListener("click", this.closeOnOutsideClick)
    document.addEventListener("keydown", this.closeOnEscape)
  }

  disconnect() {
    document.removeEventListener("click", this.closeOnOutsideClick)
    document.removeEventListener("keydown", this.closeOnEscape)
  }

  toggle(event) {
    event.preventDefault()
    if (this.panelTarget.classList.contains("hidden")) this.open()
    else this.close()
  }

  open() {
    if (!this.rendered) this.render()
    this.resetPosition()
    this.panelTarget.classList.remove("hidden")

    // The composer form wrapper has `overflow-hidden` (for its rounded corners), so
    // an absolutely-positioned panel growing upward (bottom-full) gets CLIPPED to the
    // form box and is barely visible. Position the panel with `position: fixed`
    // instead — fixed elements escape every overflow-hidden ancestor — and compute
    // its place from the button's rect: bottom edge a gap above the button (so it
    // grows upward, away from the composer), left clamped into the viewport. Inline
    // styles override the Tailwind anchor classes and avoid relying on Tailwind
    // scanning JS-toggled class names.
    const margin = 8
    const gap = 8
    const panel = this.panelTarget
    const btn = this.element.getBoundingClientRect()
    const width = panel.offsetWidth

    let left = btn.left
    const maxLeft = window.innerWidth - margin - width
    if (left > maxLeft) left = maxLeft
    if (left < margin) left = margin

    panel.style.position = "fixed"
    panel.style.margin = "0"
    panel.style.left = `${left}px`
    panel.style.right = "auto"
    panel.style.top = "auto"
    panel.style.bottom = `${window.innerHeight - btn.top + gap}px`

    this.searchTarget.focus()
  }

  close() {
    this.panelTarget.classList.add("hidden")
    this.resetPosition()
  }

  resetPosition() {
    const s = this.panelTarget.style
    s.position = s.margin = s.left = s.right = s.top = s.bottom = ""
  }

  // Insert the picked emoji into the composer textarea at the caret, then keep the
  // panel open so several emoji can be added in a row.
  insert(event) {
    event.preventDefault()
    const char = event.params.char
    const el = this.inputElement()
    if (!el) return

    const start = el.selectionStart ?? el.value.length
    const end = el.selectionEnd ?? el.value.length
    el.value = el.value.slice(0, start) + char + el.value.slice(end)
    const caret = start + char.length
    el.setSelectionRange(caret, caret)
    el.focus()
    // Let composer_controller#resize (and mention#input) run.
    el.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Scroll the chosen category section to the top of the grid's scroll area.
  jump(event) {
    event.preventDefault()
    const section = this.gridTarget.querySelector(`#${event.params.section}`)
    if (!section) return
    this.gridTarget.scrollTop +=
      section.getBoundingClientRect().top - this.gridTarget.getBoundingClientRect().top
  }

  // Local substring match over each emoji's "name + slug words" keyword string;
  // hide non-matching buttons and any section left with nothing visible.
  search() {
    const q = this.searchTarget.value.trim().toLowerCase()
    this.gridTarget.querySelectorAll("[data-keywords]").forEach((b) => {
      b.classList.toggle("hidden", q !== "" && !b.dataset.keywords.includes(q))
    })
    this.gridTarget.querySelectorAll("[data-emoji-section]").forEach((s) => {
      s.classList.toggle("hidden", !s.querySelector("[data-keywords]:not(.hidden)"))
    })
  }

  // --- internals ---------------------------------------------------------

  // The textarea lives on the composer root (data-controller="composer ..."), which
  // is this wrapper's ancestor. The `~=` token match deliberately matches "composer"
  // and not this element's own "composer-emoji".
  inputElement() {
    const root = this.element.closest("[data-controller~='composer']")
    return root ? root.querySelector("[data-composer-target='input']") : null
  }

  render() {
    const tabs = []
    const sections = []

    EMOJI_GROUPS.forEach((group, i) => {
      const id = `emoji-group-${i}`
      tabs.push(
        `<button type="button" title="${group.name}" ` +
          `data-action="composer-emoji#jump" data-composer-emoji-section-param="${id}" ` +
          `class="shrink-0 grid place-items-center w-7 h-7 rounded-md text-base leading-none t-fast hover:bg-bg press">` +
          `${group.emojis[0].char}</button>`
      )

      const buttons = group.emojis
        .map(
          (e) =>
            `<button type="button" title="${e.name}" ` +
            `data-action="composer-emoji#insert" data-composer-emoji-char-param="${e.char}" ` +
            `data-keywords="${e.keywords}" ` +
            `class="grid place-items-center w-8 h-8 rounded-md text-[20px] leading-none t-fast hover:bg-bg press">` +
            `${e.char}</button>`
        )
        .join("")

      sections.push(
        `<div data-emoji-section id="${id}" class="mb-1">` +
          `<div class="sticky top-0 px-1 py-1 bg-surface text-[11px] font-semibold uppercase tracking-wide text-text-2">${group.name}</div>` +
          `<div class="grid grid-cols-8 gap-0.5">${buttons}</div>` +
          `</div>`
      )
    })

    this.tabsTarget.innerHTML = tabs.join("")
    this.gridTarget.innerHTML = sections.join("")
    this.rendered = true
  }

  closeOnOutsideClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }
}
