import { Controller } from "@hotwired/stimulus"
import { cable, Turbo } from "@hotwired/turbo-rails"

// Subscribes a channel's member list to its PresenceChannel and applies incoming
// Turbo Stream broadcasts (a member's presence dot changing). Holding the
// subscription also marks THIS account online server-side; a heartbeat refreshes
// the Redis TTL so we don't expire while the tab is open. The server authorizes
// via ChannelPolicy#presence? — a non-member is simply rejected and pings nothing.
const HEARTBEAT_MS = 15000 // half the server-side presence TTL (30s)

export default class extends Controller {
  static values = { channelId: Number }

  async connect() {
    this.subscription = await cable.subscribeTo(
      { channel: "PresenceChannel", channel_id: this.channelIdValue },
      { received: (data) => Turbo.renderStreamMessage(data) }
    )
    this.heartbeat = setInterval(() => this.subscription.perform("ping"), HEARTBEAT_MS)
  }

  disconnect() {
    clearInterval(this.heartbeat)
    this.subscription?.unsubscribe()
  }
}
