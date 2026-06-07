import { Controller } from "@hotwired/stimulus"
import { cable, Turbo } from "@hotwired/turbo-rails"

// Subscribes the open Room to its RoomChannel and applies incoming Turbo Stream
// broadcasts (new messages). The server authorizes the subscription via
// RoomPolicy; an unauthorized account is simply rejected and receives nothing.
export default class extends Controller {
  static values = { roomId: Number }

  async connect() {
    this.subscription = await cable.subscribeTo(
      { channel: "RoomChannel", room_id: this.roomIdValue },
      { received: (data) => Turbo.renderStreamMessage(data) }
    )
  }

  disconnect() {
    this.subscription?.unsubscribe()
  }
}
