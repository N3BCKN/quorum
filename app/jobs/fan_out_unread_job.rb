# Increments unread counters at every RECIPIENT of a new message (never the
# author) and pushes the updated nav badges to each recipient's own signed stream
# `account:#{id}:unread`. Enqueued alongside the existing message broadcast — the
# single increment point — so neither the send path nor MessageComponent changes.
#
# Idempotent: Unread.bump no-ops on a message id already counted (job retry safe).
# Scalable: bumps are Redis-only (no COUNT on the hot path); recipients are capped
# and the cap is logged, never silently truncated.
#
# Security: room recipients are filtered to members whose rank clears the room's
# min_role — a member who can't enter a restricted room is never incremented, so
# the badge can't leak the room's existence/activity. The payload carries only a
# count + a dom id the recipient already has access to (never body or author).
#
# Mentions are no longer parsed here: ResolveMentions persists Mention rows at send
# time (against the SAME MessageRecipients boundary), and we read the flag from
# those rows — so the badge's @-indicator comes from the durable model.
class FanOutUnreadJob < ApplicationJob
  queue_as :realtime

  MAX_RECIPIENTS = 500 # mirror Presence::MAX_LOOKUP; truncation is logged.

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message && !message.deleted?

    case message.messageable
    when Room then fan_out_room(message, message.messageable)
    when Conversation then fan_out_conversation(message, message.messageable)
    end
  end

  private

  def fan_out_room(message, room)
    # THREADS-3: a thread reply NEVER touches the room's main unread counter (count OR
    # mention) — it would inflate the room badge with messages that don't live in the
    # main stream and break the meaning of last_read_message_id. The thread carries its
    # OWN "new replies" signal (ThreadRead / new-dot, fanned out by BroadcastThreadReplyJob)
    # and offline mentions still email (NotifyOfflineRecipientsJob). The cold-path twin of
    # this guard is NavUnread#backfill (parent_message_id IS NULL) — the two MUST agree.
    return if message.parent_message_id

    recipients = MessageRecipients.for(message)
    # A collective scope (@everyone / @here) flags EVERY recipient as mentioned — no
    # per-person Mention row exists, the scope IS the source. `none` falls back to the
    # durable individual mentions. Recipients stay the same MessageRecipients boundary,
    # so a collective @ never badges a room the recipient can't read.
    collective = !message.mention_scope_none?
    mentioned = collective ? nil : mentioned_ids(message)
    channel = room.channel
    channel_room_ids = channel.rooms.pluck(:id)

    each_recipient(recipients) do |account_id|
      room_badge = Unread.bump(account_id, Unread.room_scope(room.id), message.id,
                               mentioned: collective || mentioned.include?(account_id))
      broadcast_badge(account_id, "unread_room_#{room.id}", room_badge)
      broadcast_badge(account_id, "unread_channel_#{channel.id}",
                      NavUnread.channel_total(account_id, channel_room_ids))
    end
  end

  def fan_out_conversation(message, conversation)
    recipients = MessageRecipients.for(message)
    mentioned = mentioned_ids(message)

    each_recipient(recipients) do |account_id|
      conv_badge = Unread.bump(account_id, Unread.conv_scope(conversation.id), message.id,
                               mentioned: mentioned.include?(account_id))
      broadcast_badge(account_id, "unread_conversation_#{conversation.id}", conv_badge)
      conv_ids = ConversationParticipant.where(account_id: account_id).pluck(:conversation_id)
      broadcast_badge(account_id, "unread_dms", NavUnread.dms_total(account_id, conv_ids))
    end
  end

  # The durable mentions for this message (already constrained to authorized
  # recipients by ResolveMentions), as the set of mentioned account ids.
  def mentioned_ids(message)
    message.mentions.pluck(:account_id).to_set
  end

  def each_recipient(ids)
    capped = ids.first(MAX_RECIPIENTS)
    if ids.size > MAX_RECIPIENTS
      Rails.logger.warn("FanOutUnreadJob: capped #{ids.size} recipients to #{MAX_RECIPIENTS}; " \
                        "the rest self-heal on next render")
    end
    capped.each { |id| yield id }
  end

  def broadcast_badge(account_id, dom_id, badge)
    Turbo::StreamsChannel.broadcast_replace_to(
      "account:#{account_id}:unread",
      target: dom_id,
      renderable: UnreadBadgeComponent.new(dom_id: dom_id, count: badge[:count], mentions: badge[:mentions]),
      layout: false
    )
  end
end
