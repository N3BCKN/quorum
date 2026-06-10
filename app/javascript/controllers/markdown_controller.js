import { Controller } from "@hotwired/stimulus"

// Lightweight Markdown input help for the composer textarea: toolbar buttons and
// Cmd/Ctrl+B / Cmd/Ctrl+I shortcuts that wrap the current selection. The body is
// still sent as raw Markdown text — this only assists typing. Lives alongside the
// `composer`/`mention` controllers on the same wrapper and shares its textarea via
// the `input` target.
export default class extends Controller {
  static targets = ["input"]

  bold() { this.wrap("**", "**", "bold text") }
  italic() { this.wrap("_", "_", "italic text") }
  code() { this.wrapCode() }
  quote() { this.prefixLines("> ") }
  link() { this.wrapLink() }

  keydown(event) {
    if (!(event.metaKey || event.ctrlKey) || event.altKey) return
    const key = event.key.toLowerCase()
    if (key === "b") { event.preventDefault(); this.bold() }
    else if (key === "i") { event.preventDefault(); this.italic() }
  }

  // ── helpers ──────────────────────────────────────────────────────────────

  get input() { return this.inputTarget }

  selection() {
    const el = this.input
    return { start: el.selectionStart, end: el.selectionEnd, value: el.value }
  }

  // Replace [start,end) with `text` and place the selection at
  // [selStart,selEnd) (absolute offsets), then refocus + fire input so the
  // composer auto-resize/preview stay in sync.
  replace(start, end, text, selStart, selEnd) {
    const el = this.input
    el.setRangeText(text, start, end, "preserve")
    el.focus()
    el.setSelectionRange(selStart, selEnd)
    el.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Wrap the selection in before/after markers. With no selection, insert a
  // placeholder and select it so the user can type over it. If the selection is
  // already wrapped, unwrap (toggle off).
  wrap(before, after, placeholder) {
    const { start, end, value } = this.selection()
    const selected = value.slice(start, end)

    if (selected.length === 0) {
      const text = before + placeholder + after
      this.replace(start, end, text, start + before.length, start + before.length + placeholder.length)
      return
    }

    const outer = value.slice(start - before.length, end + after.length)
    if (outer === before + selected + after) {
      // Toggle off: strip the surrounding markers.
      this.replace(start - before.length, end + after.length, selected, start - before.length, start - before.length + selected.length)
      return
    }

    this.replace(start, end, before + selected + after, start + before.length, end + before.length)
  }

  // Inline `code` for a single-line selection, fenced ``` block for multi-line.
  wrapCode() {
    const { start, end, value } = this.selection()
    const selected = value.slice(start, end)
    if (selected.includes("\n")) {
      const text = "```\n" + selected + "\n```"
      this.replace(start, end, text, start + 4, start + 4 + selected.length)
    } else {
      this.wrap("`", "`", "code")
    }
  }

  // Prefix every line touched by the selection with `marker` (used for quotes).
  prefixLines(marker) {
    const { start, end, value } = this.selection()
    const lineStart = value.lastIndexOf("\n", start - 1) + 1
    const block = value.slice(lineStart, end)
    const prefixed = block.split("\n").map((line) => marker + line).join("\n")
    this.replace(lineStart, end, prefixed, lineStart, lineStart + prefixed.length)
  }

  // [selection](url) — select the `url` portion so the user can paste/type it.
  wrapLink() {
    const { start, end, value } = this.selection()
    const selected = value.slice(start, end) || "text"
    const text = `[${selected}](url)`
    const urlStart = start + selected.length + 3 // after "[selected]("
    this.replace(start, end, text, urlStart, urlStart + 3)
  }
}
