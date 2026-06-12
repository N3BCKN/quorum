import { Controller } from "@hotwired/stimulus"

// "/" command autocomplete for the composer. Mirrors mention_controller, but the
// trigger is anchored to the START of the textarea: a command is only the leading
// "/word" before the caret (no space yet typed), so "/path/to/x" or a "/" mid-message
// never opens the menu. Selecting inserts "/name " — the server still recognizes and
// enforces the command on send (this is a cosmetic hint).
//
// Shares the textarea with composer_controller and mention_controller: its keydown
// action is wired BEFORE composer's, so while the menu is open it swallows
// Enter/↑/↓/Esc (stopImmediatePropagation) and the message is NOT sent.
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

  // The leading "/word" command token, or null when the caret isn't inside one
  // (anything before the slash, or a space after it, disqualifies it).
  currentToken() {
    const el = this.inputTarget
    const caret = el.selectionStart
    const before = el.value.slice(0, caret)
    const match = before.match(/^\/([a-z0-9_-]*)$/i)
    if (!match) return null
    return { start: 0, end: caret, query: match[1] }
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
    this.select(event.currentTarget.dataset.commandName)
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
    this.options = Array.from(this.menuTarget.querySelectorAll(".command-option"))
    if (this.options.length === 0) return this.close()

    this.open()
    this.setActive(0)
  }

  selectActive() {
    const option = this.options[this.activeIndex]
    if (option) this.select(option.dataset.commandName)
  }

  select(commandName) {
    const token = this.currentToken()
    if (!token) return this.close()

    const el = this.inputTarget
    const insert = `/${commandName} `
    el.value = insert + el.value.slice(token.end)
    const caret = insert.length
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
