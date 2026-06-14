class BroadcastPinJob < ApplicationJob
  queue_as :realtime

  # Re-renders the message row (the SAME component used at page load) and REPLACES it
  # in place for every subscriber, so a pin/unpin updates the shared pin indicator +
  # the Pin/Unpin toolbar label live in rooms and DMs alike. Rendering happens here
  # (background), never in the request path or a channel callback (realtime/scalability).
  #
  # A pin is SHARED state, so — unlike the private "Saved" mark — it belongs in the
  # viewer-agnostic broadcast fragment: one render is correct for everyone (same
  # pattern as BroadcastReactionJob; per-viewer toolbar visibility is still applied
  # client-side). Idempotent: a missing/odd message is a safe no-op.
  def perform(message_id)
    message = Message.with_attached_documents.find_by(id: message_id)
    return unless message

    messageable = message.messageable
    pinned = message.pinned? # current shared state (post-toggle)
    message.mentions.includes(:account).load # preload for mentioned_account_map (no N+1)
    mentioned_accounts = message.mentioned_account_map

    case messageable
    when Room
      component = MessageComponent.new(
        message: message,
        display_name: author_display_name(messageable, message),
        reactor_names: room_reactor_names(messageable, message),
        mentioned_accounts: mentioned_accounts,
        pinned: pinned
      )
      stream = "room:#{messageable.id}"
    when Conversation
      component = DmMessageComponent.new(
        message: message,
        author_name: message.author.account_name,
        reactor_names: dm_reactor_names(message),
        mentioned_accounts: mentioned_accounts,
        pinned: pinned
      )
      stream = "conversation:#{messageable.id}"
    else
      return
    end

    # layout: false is required for renderable: with the StreamsChannel class method
    # (it does NOT auto-suppress the layout) — same as the other broadcast jobs.
    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: ActionView::RecordIdentifier.dom_id(message),
      renderable: component,
      layout: false
    )

    # Keep the header's pinned-count badge in sync (kept-only count, matches the panel).
    badge = PinnedCountBadgeComponent.new(messageable: messageable, count: pinned_count(messageable))
    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: badge.dom_id,
      renderable: badge,
      layout: false
    )
  end

  private

  def pinned_count(messageable)
    messageable.messages.joins(:pin).where(messages: { deleted_at: nil }).count
  end

  def author_display_name(room, message)
    room.channel.memberships.status_active
        .find_by(account_id: message.author_id)&.display_name ||
      message.author.account_name
  end

  def room_reactor_names(room, message)
    ids = message.reactions.map(&:account_id).uniq
    return {} if ids.empty?

    room.channel.memberships.where(account_id: ids).pluck(:account_id, :display_name).to_h
  end

  def dm_reactor_names(message)
    ids = message.reactions.map(&:account_id).uniq
    return {} if ids.empty?

    Account.where(id: ids).pluck(:id, :account_name).to_h
  end
end
