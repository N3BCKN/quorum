class BroadcastThreadReplyJob < ApplicationJob
  queue_as :realtime

  # Live delivery of a NEW thread reply (THREADS-2). A reply must NOT reach the main
  # room timeline (that was the whole point of THREADS-1) — instead it goes to the
  # narrow per-thread stream "thread:#{root.id}", which only the open thread panel
  # subscribes to (ThreadChannel, authorized by RoomPolicy). Three broadcasts:
  #   1. append the reply bubble to the open panel (every subscriber, poster included —
  #      so the POST response only resets the composer, mirroring the DM-2 lesson);
  #   2. refresh the panel's reply-count divider;
  #   3. refresh the LIGHTWEIGHT "N replies" indicator on the root in the room timeline
  #      (indicator element only — never the reply itself, so nothing leaks to the room).
  # Rendering happens here (background), never in the channel callback (realtime/scalability).
  # Idempotent: a missing/non-reply message or a non-Room messageable is a safe no-op.
  def perform(reply_id)
    reply = Message.with_attached_documents.find_by(id: reply_id)
    return unless reply&.parent_message_id

    root = Message.find_by(id: reply.parent_message_id)
    return unless root

    room = reply.messageable
    return unless room.is_a?(Room) # rooms only; DMs have no threads this phase

    # Author's per-channel display_name (never account_name), same resolution as
    # BroadcastRoomMessageJob, falling back to the global handle if no membership.
    display_name = room.channel.memberships.status_active
                       .find_by(account_id: reply.author_id)&.display_name ||
                   reply.author.account_name

    # Highlight the same @-handles on the broadcast row as on the initial panel render —
    # read from the durable Mention rows ResolveMentions persisted at send time (no N+1).
    reply.mentions.includes(:account).load
    mentioned_accounts = reply.mentioned_account_map

    root_dom_id = ActionView::RecordIdentifier.dom_id(root)

    # 1. Append the reply to the open thread panel (poster included — see DM-2). The
    #    "thread" prefix matches the panel copy's ids and avoids colliding with the
    #    timeline. layout: false is required for renderable: with the StreamsChannel
    #    class method (it does NOT auto-suppress the layout) — without it the client
    #    drops the broadcast. Same as the other message jobs.
    Turbo::StreamsChannel.broadcast_append_to(
      "thread:#{root.id}",
      target: "thread_#{root_dom_id}_replies_list",
      renderable: MessageComponent.new(message: reply, display_name: display_name,
                                       mentioned_accounts: mentioned_accounts, dom_id_prefix: "thread"),
      layout: false
    )

    # 2. Refresh the reply-count divider inside the panel (root read fresh from DB, so
    #    the atomic replies_count bump in CreateRoomMessage is already reflected).
    Turbo::StreamsChannel.broadcast_update_to(
      "thread:#{root.id}",
      target: "thread_#{root_dom_id}_count",
      html: "#{root.replies_count} #{'reply'.pluralize(root.replies_count)}",
      layout: false
    )

    # 3. Refresh ONLY the "N replies" indicator on the root in the room timeline —
    #    lightweight (no reply markup leaves for the room stream). The stable wrapper id
    #    exists even at 0 replies, so this also covers the first reply (0→1).
    Turbo::StreamsChannel.broadcast_replace_to(
      "room:#{room.id}",
      target: "#{root_dom_id}_thread_indicator",
      renderable: ThreadIndicatorComponent.new(message: root),
      layout: false
    )

    # 4. THREADS-3 — per-VIEWER "new replies" dot. The indicator above is viewer-agnostic;
    #    this dot is personal, so it goes to each participant's OWN signed stream
    #    (account:#{id}:unread, already subscribed by the nav on every room page), targeting
    #    the sibling element TimelineRowComponent renders OUTSIDE the row.
    fan_out_new_dots(reply, root)
  end

  private

  # The dot reaches the thread's PARTICIPANTS: people who previously opened it
  # (ThreadRead) plus the root author — minus the replier (no self-notify, handled by
  # MessageRecipients excluding the author). Intersected with MessageRecipients.for(reply)
  # (the SAME access boundary as the badge / mention fan-out) so the dot can never reach
  # someone who lost access / was banned, and it carries no message content (just a signal).
  # Capped like FanOutUnreadJob; anyone dropped self-heals on the next room load.
  def fan_out_new_dots(reply, root)
    authorized = MessageRecipients.for(reply).to_set
    engaged = ThreadRead.where(root_message_id: root.id).pluck(:account_id)
    participants = (engaged << root.author_id).uniq.select { |id| authorized.include?(id) }

    participants.first(FanOutUnreadJob::MAX_RECIPIENTS).each do |account_id|
      Turbo::StreamsChannel.broadcast_replace_to(
        "account:#{account_id}:unread",
        target: "thread_newdot_#{root.id}",
        renderable: ThreadNewDotComponent.new(message: root, new: true),
        layout: false
      )
    end
  end
end
