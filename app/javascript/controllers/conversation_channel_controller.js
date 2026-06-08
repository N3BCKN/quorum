import { Controller } from "@hotwired/stimulus"
import { cable, Turbo } from "@hotwired/turbo-rails"

// Subscribes the open Conversation to its ConversationChannel and applies incoming
// Turbo Stream broadcasts (new DMs). The server authorizes the subscription via
// ConversationPolicy; a non-participant is simply rejected and receives nothing.
export default class extends Controller {
  static values = { conversationId: Number }

  async connect() {
    this.subscription = await cable.subscribeTo(
      { channel: "ConversationChannel", conversation_id: this.conversationIdValue },
      { received: (data) => Turbo.renderStreamMessage(data) }
    )
  }

  disconnect() {
    this.subscription?.unsubscribe()
  }
}
