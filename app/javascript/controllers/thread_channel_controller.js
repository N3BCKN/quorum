import { Controller } from "@hotwired/stimulus"
import { cable, Turbo } from "@hotwired/turbo-rails"

// Subscribes the OPEN thread panel to its ThreadChannel and applies incoming Turbo
// Stream broadcasts (new replies + reply count). The server authorizes the
// subscription via RoomPolicy (same gate as the room); an unauthorized account is
// rejected and receives nothing. Mounted INSIDE the panel's turbo-frame body, so
// switching to another thread (frame src changes → body replaced) disconnects this
// subscription and connects a fresh one for the new root — no cross-thread leakage.
export default class extends Controller {
  static values = { roomId: Number, messageId: Number }

  async connect() {
    this.subscription = await cable.subscribeTo(
      { channel: "ThreadChannel", room_id: this.roomIdValue, message_id: this.messageIdValue },
      { received: (data) => Turbo.renderStreamMessage(data) }
    )
  }

  disconnect() {
    this.subscription?.unsubscribe()
  }
}
