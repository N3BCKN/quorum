class BroadcastReactionJob < ApplicationJob
  queue_as :realtime

  # Re-renders the message row (the SAME component used at page load) and REPLACES
  # it in place for every subscriber of the message's stream, so a reaction change
  # updates the bar live in rooms and DMs alike. Rendering happens here
  # (background), never in the channel callback (realtime/scalability).
  #
  # Polymorphic: branch once on messageable to pick the room vs DM component +
  # stream. The fragment is viewer-agnostic — reaction_bar_controller applies the
  # per-viewer "mine" highlight client-side — so one broadcast is correct for all
  # subscribers (same pattern as the DM bubble's .dm-own).
  #
  # Idempotent: a missing message or an unexpected messageable is a safe no-op.
  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message

    messageable = message.messageable
    # Preserve the @-highlight (and clickable hovercard) when re-rendering the row for a
    # reaction change. Collective scope rides on the message itself (mention_scope).
    message.mentions.includes(:account).load # preload for mentioned_account_map (no N+1)
    mentioned_accounts = message.mentioned_account_map
    # Shared pin state must survive this re-render (it's viewer-agnostic too), else a
    # reaction would visually unpin the row until reload. One cheap lookup.
    pinned = message.pinned?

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

    # layout: false is required for renderable: with the StreamsChannel class
    # method (it does NOT auto-suppress the layout like Turbo::Broadcastable) —
    # without it the client drops the broadcast. Same as the message jobs.
    Turbo::StreamsChannel.broadcast_replace_to(
      stream,
      target: ActionView::RecordIdentifier.dom_id(message),
      renderable: component,
      layout: false
    )
  end

  private

  # Author's per-channel display_name (never account_name), same resolution as
  # BroadcastRoomMessageJob, falling back to the global handle if no membership.
  def author_display_name(room, message)
    room.channel.memberships.status_active
        .find_by(account_id: message.author_id)&.display_name ||
      message.author.account_name
  end

  # Reactor names for the hover tooltip. Rooms use per-channel display_name; one
  # bounded query over just this message's reactor ids (no N+1).
  def room_reactor_names(room, message)
    ids = message.reactions.map(&:account_id).uniq
    return {} if ids.empty?

    room.channel.memberships.where(account_id: ids).pluck(:account_id, :display_name).to_h
  end

  # DMs have no per-channel identity — reactor names are the global account_name.
  def dm_reactor_names(message)
    ids = message.reactions.map(&:account_id).uniq
    return {} if ids.empty?

    Account.where(id: ids).pluck(:id, :account_name).to_h
  end
end
