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
class FanOutUnreadJob < ApplicationJob
  queue_as :realtime

  MAX_RECIPIENTS = 500 # mirror Presence::MAX_LOOKUP; truncation is logged.
  HANDLE = /@([a-z0-9._-]+)/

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
    recipients = room_recipient_ids(room, message.author_id)
    mentioned = mentioned_ids(message.body, recipients)
    channel = room.channel
    channel_room_ids = channel.rooms.pluck(:id)

    each_recipient(recipients) do |account_id|
      room_badge = Unread.bump(account_id, Unread.room_scope(room.id), message.id,
                               mentioned: mentioned.include?(account_id))
      broadcast_badge(account_id, "unread_room_#{room.id}", room_badge)
      broadcast_badge(account_id, "unread_channel_#{channel.id}",
                      NavUnread.channel_total(account_id, channel_room_ids))
    end
  end

  def fan_out_conversation(message, conversation)
    recipients = conversation.conversation_participants.where.not(account_id: message.author_id)
                             .pluck(:account_id)
    mentioned = mentioned_ids(message.body, recipients)

    each_recipient(recipients) do |account_id|
      conv_badge = Unread.bump(account_id, Unread.conv_scope(conversation.id), message.id,
                               mentioned: mentioned.include?(account_id))
      broadcast_badge(account_id, "unread_conversation_#{conversation.id}", conv_badge)
      conv_ids = ConversationParticipant.where(account_id: account_id).pluck(:conversation_id)
      broadcast_badge(account_id, "unread_dms", NavUnread.dms_total(account_id, conv_ids))
    end
  end

  # Active members whose rank clears the room's min_role gate (RoomPolicy#show?
  # semantics), excluding the author.
  def room_recipient_ids(room, author_id)
    scope = room.channel.memberships.status_active.where.not(account_id: author_id)
    scope = scope.where("role >= ?", Room.min_roles[room.min_role]) if room.min_role
    scope.pluck(:account_id)
  end

  # account_name is the global, unique handle (normalized lowercase). Resolve @-tokens
  # to recipient account ids; never mention someone who isn't a recipient.
  def mentioned_ids(body, candidate_ids)
    return Set.new if body.blank? || candidate_ids.empty?

    handles = body.downcase.scan(HANDLE).flatten.uniq
    return Set.new if handles.empty?

    Account.where(account_name: handles, id: candidate_ids).pluck(:id).to_set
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
