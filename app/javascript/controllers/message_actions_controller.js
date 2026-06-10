import { Controller } from "@hotwired/stimulus"
import { seedSaved, isSaved, setSaved } from "controllers/saved_store"

// Per-row edit/delete/pin/save actions for a message (room and DM share this controller).
//
// Visibility is decided per-viewer on the client — same approach as
// dm_message_controller's .dm-own and reaction_bar_controller's .reaction-mine:
// the broadcast fragment is viewer-agnostic, so one render is correct for everyone
// and we reveal only the controls THIS viewer may use. This is cosmetic; the real
// gate is MessagePolicy on the PATCH/DELETE (server-side). Viewer id comes from the
// nearest [data-viewer-id] ancestor (the message list); room moderation capability
// from [data-viewer-can-moderate] (absent in DMs → false).
//
// Edit is inline: swap the body for a textarea, fetch a PATCH, and let the broadcast
// replace the row (text + "edited"). Delete fetches a DELETE; the tombstone arrives
// via the same broadcast. We never mutate the row's content here — the server render
// is the single source of truth (design-system: no markup duplicated in JS).
export default class extends Controller {
  static values = {
    authorId: Number, messageId: Number, url: String, room: Boolean,
    pinUrl: String, saveUrl: String, pinned: Boolean, saved: Boolean
  }
  static targets = ["toolbar", "edit", "delete", "display", "form", "input", "error", "pin", "save"]

  connect() {
    const host = this.element.closest("[data-viewer-id]")
    if (!host || !this.hasToolbarTarget) return // deleted rows carry no controls

    const viewerId = Number(host.dataset.viewerId)
    const isAuthor = viewerId === this.authorIdValue
    const canModerate =
      this.element.closest("[data-viewer-can-moderate]")?.dataset.viewerCanModerate === "true"

    const canEdit = isAuthor // only the author edits their own words
    const canDelete = isAuthor || (this.roomValue && canModerate)
    // Pin is shared+moderated: in a room only a moderator/admin/owner, in a DM any
    // participant (no roles → always allowed). Mirrors MessagePolicy#pin?.
    const canPin = this.roomValue ? canModerate : true
    // Save is private and available to anyone who can read the row.
    const canSave = true

    if (canEdit) this.reveal(this.editTarget, "grid")
    if (canDelete) this.reveal(this.deleteTarget, "grid")
    if (canPin && this.hasPinTarget) this.reveal(this.pinTarget, "grid")
    if (canSave && this.hasSaveTarget) {
      this.reveal(this.saveTarget, "grid")
      // Server rendered this row as saved → add-only seed the per-viewer store (a
      // broadcast re-render carries no flag, so it never seeds/unseeds). Then apply
      // the highlight from the store so it survives broadcast replaces.
      if (this.savedValue) seedSaved(this.messageIdValue)
      this.applySavedState(isSaved(this.messageIdValue))
    }
    // Save is universal, so the toolbar is always useful — always reveal it.
    this.reveal(this.toolbarTarget, "flex")

    if (this.hasInputTarget) this.originalBody = this.inputTarget.value
  }

  // Toggle the SHARED pin. The row (indicator + Pin/Unpin label) updates for everyone
  // via the BroadcastPinJob replace, so there's nothing to mutate here — same as
  // destroy(). Direction is decided by the current shared state.
  async togglePin() {
    const method = this.pinnedValue ? "DELETE" : "POST"
    await fetch(this.pinUrlValue, {
      method,
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "text/plain" }
    })
  }

  // Toggle the PRIVATE bookmark. Optimistic: flip the store + this row's highlight
  // immediately (there is no broadcast for saves), and revert if the request fails.
  async toggleSave() {
    const id = this.messageIdValue
    const wasSaved = isSaved(id)
    setSaved(id, !wasSaved)
    this.applySavedState(!wasSaved)

    const response = await fetch(this.saveUrlValue, {
      method: wasSaved ? "DELETE" : "POST",
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "text/plain" }
    })

    if (!response.ok) {
      setSaved(id, wasSaved)
      this.applySavedState(wasSaved)
    }
  }

  applySavedState(saved) {
    if (!this.hasSaveTarget) return
    const button = this.saveTarget
    button.title = saved ? "Saved" : "Save"
    button.classList.toggle("text-accent", saved)
    button.classList.toggle("text-text-2", !saved)
    // Fill the bookmark when saved for an unmistakable on/off read.
    button.querySelector("svg")?.setAttribute("fill", saved ? "currentColor" : "none")
  }

  reveal(el, display) {
    el.classList.remove("hidden")
    el.classList.add(display)
  }

  edit() {
    this.displayTarget.classList.add("hidden")
    this.toolbarTarget.classList.add("hidden")
    this.formTarget.classList.remove("hidden")
    this.clearError()
    this.resize()
    const input = this.inputTarget
    input.focus()
    input.setSelectionRange(input.value.length, input.value.length)
  }

  cancel() {
    this.inputTarget.value = this.originalBody ?? ""
    this.formTarget.classList.add("hidden")
    this.displayTarget.classList.remove("hidden")
    this.toolbarTarget.classList.remove("hidden")
    this.clearError()
  }

  async save() {
    const body = this.inputTarget.value
    const response = await fetch(this.urlValue, {
      method: "PATCH",
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "text/plain" },
      body: new URLSearchParams({ "message[body]": body })
    })
    // On success the broadcast replace swaps this whole row for the updated render,
    // so there's nothing to do here. On failure (e.g. empty body) keep the editor
    // open and surface the server's message.
    if (!response.ok) this.showError((await response.text()) || "Couldn't save the edit")
  }

  async destroy() {
    if (!window.confirm("Delete this message? This can't be undone.")) return
    await fetch(this.urlValue, {
      method: "DELETE",
      headers: { "X-CSRF-Token": this.csrfToken, Accept: "text/plain" }
    })
    // The tombstone arrives via the broadcast replace — nothing to do here.
  }

  keydown(event) {
    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault()
      this.save()
    } else if (event.key === "Escape") {
      event.preventDefault()
      this.cancel()
    }
    this.resize()
  }

  resize() {
    const el = this.inputTarget
    el.style.height = "auto"
    el.style.height = `${el.scrollHeight}px`
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.classList.remove("hidden")
  }

  clearError() {
    this.errorTarget.textContent = ""
    this.errorTarget.classList.add("hidden")
  }

  get csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }
}
