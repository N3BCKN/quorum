class BroadcastRoomMessageJob < ApplicationJob
  queue_as :realtime

  # Renders the SAME MessageComponent used at initial page load and appends it to
  # the room's message list for every subscriber of "room:#{room.id}". Rendering
  # happens here (background), never in the channel callback (realtime/scalability).
  # Idempotent: a deleted message or non-Room messageable is a safe no-op.
  def perform(message_id)
    message = Message.with_attached_documents.find_by(id: message_id)
    return unless message
    # Thread replies never append to the main timeline (THREADS-1) — defensive guard
    # mirroring the enqueue gate in CreateRoomMessage; their realtime delivery is phase 2.
    return if message.parent_message_id

    room = message.messageable
    return unless room.is_a?(Room) # rooms only; DM delivery is a later slice

    display_name = room.channel.memberships.status_active
                       .find_by(account_id: message.author_id)&.display_name ||
                   message.author.account_name

    # Highlight (and make clickable) the same @-handles on the broadcast row as on the
    # initial render — read from the durable Mention rows ResolveMentions persisted at
    # send time. The collective scope (mention_scope) rides on the message itself.
    message.mentions.includes(:account).load # preload for mentioned_account_map (no N+1)
    mentioned_accounts = message.mentioned_account_map

    # layout: false is required here — unlike Turbo::Broadcastable (the model
    # concern), the StreamsChannel class method does NOT auto-suppress the layout
    # for renderable:, so without it the component renders wrapped in the full
    # application HTML document and the client drops the broadcast.
    # Append the TimelineRowComponent wrapper (not the bare row) so a freshly-appended
    # root already carries its per-viewer thread new-dot target (thread_newdot_<id>) —
    # otherwise a later reply's per-account dot push would hit a missing element and the
    # dot would only appear on reload (THREADS-3). thread_new is false at birth (no replies
    # yet); the dot is filled later by BroadcastThreadReplyJob's per-account fan-out.
    Turbo::StreamsChannel.broadcast_append_to(
      "room:#{room.id}",
      target: "#{ActionView::RecordIdentifier.dom_id(room)}_messages_list",
      renderable: TimelineRowComponent.new(message: message, thread_new: false,
                                           display_name: display_name,
                                           mentioned_accounts: mentioned_accounts),
      layout: false
    )
  end
end
