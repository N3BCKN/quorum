import { Controller } from "@hotwired/stimulus"

// @-mention autocomplete for the composer. Watches the textarea for an `@token`
// ending at the caret, fetches matching members from the room/conversation
// endpoint (server-rendered rows — no markup built here), and lets the user pick
// one with the keyboard or mouse. Selecting inserts the GLOBAL `@account_name`.
//
// Shares the textarea with composer_controller: its keydown action is wired BEFORE
// composer's, so while the menu is open this controller swallows Enter/↑/↓/Esc
// (stopImmediatePropagation) and the message is NOT sent.
export default class extends Controller {
  static targets = ["input", "menu"]
  static values = { url: String }

  connect() {
    this.options = []
    this.activeIndex = 0
    this.requestId = 0
    this.onDocClick = this.onDocClick.bind(this)
    document.addEventListener("click", this.onDocClick)
  }

  disconnect() {
    document.removeEventListener("click", this.onDocClick)
    if (this.debounce) clearTimeout(this.debounce)
  }

  // Caret-anchored mention token, or null when the caret isn't inside one.
  currentToken() {
    const el = this.inputTarget
    const caret = el.selectionStart
    const before = el.value.slice(0, caret)
    const match = before.match(/(?:^|\s)@([a-z0-9._-]*)$/i)
    if (!match) return null
    return { start: caret - match[1].length - 1, end: caret, query: match[1] }
  }

  input() {
    const token = this.currentToken()
    if (!token) return this.close()
    this.scheduleFetch(token.query)
  }

  keydown(event) {
    if (!this.isOpen) return

    switch (event.key) {
      case "ArrowDown":
        event.preventDefault(); event.stopImmediatePropagation()
        this.move(1); break
      case "ArrowUp":
        event.preventDefault(); event.stopImmediatePropagation()
        this.move(-1); break
      case "Enter":
      case "Tab":
        if (this.options.length) {
          event.preventDefault(); event.stopImmediatePropagation()
          this.selectActive()
        }
        break
      case "Escape":
        event.preventDefault(); event.stopImmediatePropagation()
        this.close(); break
    }
  }

  // mousedown (not click) so we act before the textarea blurs.
  selectOption(event) {
    event.preventDefault()
    this.select(event.currentTarget.dataset.accountName)
  }

  hover(event) {
    const index = this.options.indexOf(event.currentTarget)
    if (index >= 0) this.setActive(index)
  }

  // --- internals ---------------------------------------------------------

  scheduleFetch(query) {
    if (this.debounce) clearTimeout(this.debounce)
    this.debounce = setTimeout(() => this.fetchSuggestions(query), 120)
  }

  async fetchSuggestions(query) {
    if (!this.hasUrlValue) return
    const id = ++this.requestId
    const url = `${this.urlValue}?q=${encodeURIComponent(query)}`

    let html = ""
    try {
      const response = await fetch(url, { headers: { Accept: "text/html" } })
      if (!response.ok) return this.close()
      html = await response.text()
    } catch {
      return this.close()
    }
    if (id !== this.requestId) return // a newer keystroke superseded this fetch

    this.menuTarget.innerHTML = html
    this.options = Array.from(this.menuTarget.querySelectorAll(".mention-option"))
    if (this.options.length === 0) return this.close()

    this.open()
    this.setActive(0)
  }

  selectActive() {
    const option = this.options[this.activeIndex]
    if (option) this.select(option.dataset.accountName)
  }

  select(accountName) {
    const token = this.currentToken()
    if (!token) return this.close()

    const el = this.inputTarget
    const insert = `@${accountName} `
    el.value = el.value.slice(0, token.start) + insert + el.value.slice(token.end)
    const caret = token.start + insert.length
    el.setSelectionRange(caret, caret)
    this.close()
    el.focus()
    // Let composer auto-resize; the trailing space means we won't re-open.
    el.dispatchEvent(new Event("input", { bubbles: true }))
  }

  move(delta) {
    const next = (this.activeIndex + delta + this.options.length) % this.options.length
    this.setActive(next)
  }

  setActive(index) {
    this.activeIndex = index
    this.options.forEach((option, i) => {
      const selected = i === index
      option.setAttribute("aria-selected", selected)
      if (selected) option.scrollIntoView({ block: "nearest" })
    })
  }

  open() {
    this.isOpen = true
    this.menuTarget.classList.remove("hidden")
  }

  close() {
    this.isOpen = false
    this.options = []
    this.activeIndex = 0
    this.menuTarget.classList.add("hidden")
    this.menuTarget.innerHTML = ""
  }

  onDocClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }
}
