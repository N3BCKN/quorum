class BroadcastConversationMessageJob < ApplicationJob
  queue_as :realtime

  # DM twin of BroadcastRoomMessageJob: renders the SAME DmMessageComponent used at
  # initial page load and appends it to the conversation's message list for every
  # subscriber of "conversation:#{conversation.id}". Rendering happens here
  # (background), never in the channel callback (realtime/scalability).
  # Idempotent: a deleted message or non-Conversation messageable is a safe no-op.
  def perform(message_id)
    message = Message.with_attached_documents.find_by(id: message_id)
    return unless message

    conversation = message.messageable
    return unless conversation.is_a?(Conversation) # DMs only

    # DMs have no Membership, so the bubble uses the global account_name (matches
    # ConversationMessagePage and the create.turbo_stream.erb response). The
    # component is viewer-agnostic — dm_message_controller aligns each bubble per
    # viewer — so one broadcast fragment is correct for both participants.
    #
    # Highlight (and make clickable) the same @-handles on the broadcast bubble as on the
    # initial render — read from the durable Mention rows ResolveMentions persisted at send
    # time. DMs have no collective mentions, so no scope.
    message.mentions.includes(:account).load # preload for mentioned_account_map (no N+1)
    mentioned_accounts = message.mentioned_account_map

    # layout: false is required for renderable: (same reason as the room job):
    # the StreamsChannel class method does NOT auto-suppress the layout, so without
    # it the component renders wrapped in the full HTML document and the client
    # drops the broadcast.
    Turbo::StreamsChannel.broadcast_append_to(
      "conversation:#{conversation.id}",
      target: "#{ActionView::RecordIdentifier.dom_id(conversation)}_messages_list",
      renderable: DmMessageComponent.new(message: message, author_name: message.author.account_name,
                                         mentioned_accounts: mentioned_accounts),
      layout: false
    )
  end
end
