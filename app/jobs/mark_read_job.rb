# Marks a room/conversation read for one account on entry: advances the durable
# cursor (RoomRead / ConversationParticipant) to the latest message, zeroes the
# Redis counters, and pushes the cleared scope badge + recomputed rail aggregate to
# the account's own stream (so other open tabs and the rail update live too).
#
# Idempotent: the cursor only advances, Unread.reset is a plain overwrite — running
# twice is a no-op. Runs in the background so room/conversation open stays fast.
class MarkReadJob < ApplicationJob
  queue_as :realtime

  def perform(account_id, scope_type, scope_id)
    case scope_type
    when "Room" then mark_room(account_id, scope_id)
    when "Conversation" then mark_conversation(account_id, scope_id)
    end
  end

  private

  def mark_room(account_id, room_id)
    room = Room.find_by(id: room_id)
    return unless room

    membership = room.channel.memberships.status_active.find_by(account_id: account_id)
    # Re-enforce the FULL room gate here (active membership AND rank clears
    # min_role), mirroring RoomPolicy#show? — the job must not rely on its callers
    # having authorized. No access → no cursor write, no broadcast (no leak).
    return unless membership && rank_clears_gate?(room, membership)

    latest = Message.where(messageable_type: "Room", messageable_id: room.id).maximum(:id)
    advance_room_cursor(membership, room, latest)
    Unread.reset(account_id, Unread.room_scope(room.id), latest || 0)

    broadcast_badge(account_id, "unread_room_#{room.id}", count: 0, mentions: 0)
    broadcast_badge(account_id, "unread_channel_#{room.channel_id}",
                    NavUnread.channel_total(account_id, room.channel.rooms.pluck(:id)))
  end

  def mark_conversation(account_id, conversation_id)
    participant = ConversationParticipant.find_by(conversation_id: conversation_id, account_id: account_id)
    return unless participant # not a participant → nothing to mark

    latest = Message.where(messageable_type: "Conversation", messageable_id: conversation_id).maximum(:id)
    advance(participant, :last_read_message_id, latest)
    Unread.reset(account_id, Unread.conv_scope(conversation_id), latest || 0)

    broadcast_badge(account_id, "unread_conversation_#{conversation_id}", count: 0, mentions: 0)
    conv_ids = ConversationParticipant.where(account_id: account_id).pluck(:conversation_id)
    broadcast_badge(account_id, "unread_dms", NavUnread.dms_total(account_id, conv_ids))
  end

  # Mirrors RoomPolicy#role_satisfies_min_role? — open room (nil) passes; otherwise
  # the membership's rank level must reach the room's min_role level.
  def rank_clears_gate?(room, membership)
    return true if room.min_role.nil?

    Membership.roles[membership.role] >= Room.min_roles[room.min_role]
  end

  def advance_room_cursor(membership, room, latest)
    read = RoomRead.find_or_initialize_by(membership_id: membership.id, room_id: room.id)
    advance(read, :last_read_message_id, latest)
  end

  # Only move a cursor forward (never rewind) so concurrent reads/writes can't
  # un-read a message. Saves only when it actually changes.
  def advance(record, attr, latest)
    target = [ record.public_send(attr), latest ].compact.max
    return if target == record.public_send(attr)

    record.public_send("#{attr}=", target)
    record.save!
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
