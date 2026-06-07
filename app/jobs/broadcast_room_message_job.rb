class BroadcastRoomMessageJob < ApplicationJob
  queue_as :realtime

  # Renders the SAME MessageComponent used at initial page load and appends it to
  # the room's message list for every subscriber of "room:#{room.id}". Rendering
  # happens here (background), never in the channel callback (realtime/scalability).
  # Idempotent: a deleted message or non-Room messageable is a safe no-op.
  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message

    room = message.messageable
    return unless room.is_a?(Room) # rooms only; DM delivery is a later slice

    display_name = room.channel.memberships.status_active
                       .find_by(account_id: message.author_id)&.display_name ||
                   message.author.account_name

    # layout: false is required here — unlike Turbo::Broadcastable (the model
    # concern), the StreamsChannel class method does NOT auto-suppress the layout
    # for renderable:, so without it the component renders wrapped in the full
    # application HTML document and the client drops the broadcast.
    Turbo::StreamsChannel.broadcast_append_to(
      "room:#{room.id}",
      target: "#{ActionView::RecordIdentifier.dom_id(room)}_messages_list",
      renderable: MessageComponent.new(message: message, display_name: display_name),
      layout: false
    )
  end
end
