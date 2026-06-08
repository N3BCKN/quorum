import { Controller } from "@hotwired/stimulus"

// @everyone / @here as standalone tokens — mirrors ResolveMentionScope on the server.
// Module-level (NOT `static` class fields): Stimulus iterates static class properties
// to build its schema and would choke on a RegExp where it expects a value descriptor.
const EVERYONE = /(?<![a-z0-9._-])@everyone(?![a-z0-9._-])/i
const HERE = /(?<![a-z0-9._-])@here(?![a-z0-9._-])/i

// Guards a collective mention (@everyone / @here) behind a one-tap confirmation.
// This is UX ONLY — the server (RoomPolicy + ResolveMentionScope) is the real gate;
// a bypassed dialog still can't fire @everyone without the rank.
//
// On submit, if the composer body contains @everyone/@here and the send isn't yet
// confirmed, it cancels the submit and reveals an inline bar. "Notify" marks the send
// confirmed and re-submits; "Cancel" hides the bar and returns to editing. The composer
// is replaced wholesale after each send, so the confirmed flag resets per message.
export default class extends Controller {
  static targets = ["input", "bar", "summary"]
  static values = { count: Number, room: String }

  connect() {
    this.confirmed = false
  }

  // Wired to the form's submit event (before Turbo sends it).
  check(event) {
    if (this.confirmed) return // already confirmed — let it through

    const scope = this.detectScope()
    if (!scope) return // no collective mention — normal send

    event.preventDefault()
    this.summaryTarget.textContent = this.message(scope)
    this.barTarget.classList.remove("hidden")
  }

  confirm() {
    this.confirmed = true
    this.barTarget.classList.add("hidden")
    this.element.querySelector("form")?.requestSubmit()
  }

  cancel() {
    this.confirmed = false
    this.barTarget.classList.add("hidden")
    this.inputTarget?.focus()
  }

  // --- internals ---------------------------------------------------------

  // NB: not named `scope` — that shadows Stimulus's reserved `get scope()` accessor and
  // breaks controller registration.
  detectScope() {
    const body = this.inputTarget?.value || ""
    if (EVERYONE.test(body)) return "everyone"
    if (HERE.test(body)) return "here"
    return null
  }

  message(scope) {
    const where = scope === "everyone" ? "the whole channel" : `everyone in #${this.roomValue}`
    if (this.hasCountValue && this.countValue > 0 && scope === "everyone") {
      return `This will notify ${where} (~${this.countValue} ${this.countValue === 1 ? "person" : "people"}).`
    }
    return `This will notify ${where}.`
  }
}
