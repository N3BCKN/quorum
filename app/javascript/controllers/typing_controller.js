import { Controller } from "@hotwired/stimulus"
import { cable } from "@hotwired/turbo-rails"

// Drives the ephemeral "X is typing…" indicator for a Room or Conversation.
// One controller plays both roles: it emits throttled typing pulses from the
// composer (sender) AND renders who is currently typing (receiver). No state is
// persisted anywhere — each typer is held in a Map with a client-side timeout
// that clears it if no fresh pulse arrives.
const THROTTLE_MS = 3000 // emit at most one "typing" pulse per 3s while typing
const EXPIRE_MS = 5000   // drop a typer if no pulse for 5s (slightly > throttle)

export default class extends Controller {
  static values = { context: String, id: Number, viewerId: Number }
  static targets = ["indicator"]

  async connect() {
    const params = this.contextValue === "room"
      ? { channel: "TypingChannel", room_id: this.idValue }
      : { channel: "TypingChannel", conversation_id: this.idValue }

    this.typers = new Map() // account_id -> { name, timeoutId }
    this.lastEmit = 0
    this.subscription = await cable.subscribeTo(params, {
      received: (data) => this.received(data),
    })
  }

  disconnect() {
    this.typers?.forEach(({ timeoutId }) => clearTimeout(timeoutId))
    this.typers?.clear()
    this.subscription?.unsubscribe()
  }

  // Bound to the composer textarea's `input` event.
  keystroke(event) {
    if (!event.target.value.trim()) {
      this.stop()
      return
    }
    const now = Date.now()
    if (now - this.lastEmit < THROTTLE_MS) return
    this.lastEmit = now
    this.subscription?.perform("typing")
  }

  // Bound to the composer form's `turbo:submit-end` — clear immediately on send.
  sent() {
    this.stop()
  }

  stop() {
    this.lastEmit = 0
    this.subscription?.perform("stopped")
  }

  received(data) {
    if (data.account_id === this.viewerIdValue) return // never show yourself

    if (data.type === "stopped") {
      this.remove(data.account_id)
    } else if (data.type === "typing") {
      const existing = this.typers.get(data.account_id)
      if (existing) clearTimeout(existing.timeoutId)
      const timeoutId = setTimeout(() => this.remove(data.account_id), EXPIRE_MS)
      this.typers.set(data.account_id, { name: data.name, timeoutId })
      this.render()
    }
  }

  remove(accountId) {
    const entry = this.typers.get(accountId)
    if (!entry) return
    clearTimeout(entry.timeoutId)
    this.typers.delete(accountId)
    this.render()
  }

  render() {
    if (!this.hasIndicatorTarget) return

    const names = Array.from(this.typers.values()).map((t) => t.name)
    let text = ""
    if (names.length === 1) {
      text = `${names[0]} is typing…`
    } else if (names.length === 2) {
      text = `${names[0]} and ${names[1]} are typing…`
    } else if (names.length === 3) {
      text = `${names[0]}, ${names[1]} and ${names[2]} are typing…`
    } else if (names.length >= 4) {
      text = "Several people are typing…"
    }

    this.indicatorTarget.textContent = text
    this.indicatorTarget.hidden = text === ""
  }
}
