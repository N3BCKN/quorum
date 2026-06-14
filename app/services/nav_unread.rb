# Builds the unread badge data for the nav (rail per-channel, room sidebar
# per-room, DM sidebar per-conversation, DM icon total) in a handful of batched
# queries — never per-row (no N+1). Reads the hot Redis counters (Unread); for any
# cold key, backfills the general count from the durable DB cursor (RoomRead /
# ConversationParticipant) in ONE grouped query and re-seeds Redis. Aggregates
# (channel total, DM total) are SUMMED from the per-room / per-conversation
# counters — single source, no drift.
#
# Off the message-send hot path: backfill COUNTs run only on a cold key, at render.
module NavUnread
  ZERO = { count: 0, mentions: 0 }.freeze

  Summary = Struct.new(:channels, :rooms, :conversations, :dms, keyword_init: true) do
    def channel(id) = channels.fetch(id, ZERO)
    def room(id) = rooms.fetch(id, ZERO)
    def conversation(id) = conversations.fetch(id, ZERO)
  end

  module_function

  # Null-object summary so components can default `unread:` without nil checks.
  def empty = Summary.new(channels: {}, rooms: {}, conversations: {}, dms: ZERO)

  # account:        the viewer
  # channels:       all channels on the rail (per-channel totals computed for each)
  # rooms:          the current channel's rooms to expose per-room badges (subset)
  # conversations:  the DM list (per-conversation badges + DM icon total)
  def build(account:, channels:, rooms: [], conversations: [])
    memberships = account.memberships.status_active
                         .where(channel_id: channels.map(&:id)).index_by(&:channel_id)
    accessible = accessible_rooms(channels, memberships)
    room_badges = read_room_badges(account, accessible.keys)

    channel_totals = Hash.new { |h, k| h[k] = { count: 0, mentions: 0 } }
    accessible.each do |room_id, channel_id|
      b = room_badges.fetch(room_id, ZERO)
      channel_totals[channel_id][:count] += b[:count]
      channel_totals[channel_id][:mentions] += b[:mentions]
    end

    conv_badges = read_conversation_badges(account, conversations.map(&:id))

    Summary.new(
      channels: channel_totals,
      rooms: room_badges.slice(*rooms.map(&:id)),
      conversations: conv_badges,
      dms: Unread.total(conv_badges.values)
    )
  end

  # Live aggregate helpers (used by the broadcast/mark-read jobs): sum the relevant
  # per-scope Redis counters for one account. Inaccessible scopes simply have no
  # key (0), so no role filtering is needed here.
  def channel_total(account_id, room_ids)
    Unread.total(read_scopes(account_id, room_ids.map { |id| Unread.room_scope(id) }))
  end

  def dms_total(account_id, conversation_ids)
    Unread.total(read_scopes(account_id, conversation_ids.map { |id| Unread.conv_scope(id) }))
  end

  # --- private ---------------------------------------------------------------

  # { room_id => channel_id } for every room the account may enter, across all the
  # given channels. One query; role gate mirrors Room.accessible_by_level.
  def accessible_rooms(channels, memberships)
    channel_ids = channels.map(&:id)
    return {} if channel_ids.empty?

    Room.where(channel_id: channel_ids).pluck(:id, :channel_id, :min_role)
        .each_with_object({}) do |(room_id, channel_id, min_role), acc|
      membership = memberships[channel_id]
      next unless membership

      # pluck returns the enum STRING ("member"); map back to its level for compare.
      required = min_role && Room.min_roles[min_role]
      level = Membership.roles[membership.role]
      acc[room_id] = channel_id if required.nil? || required <= level
    end
  end

  def read_room_badges(account, room_ids)
    return {} if room_ids.empty?

    read = Unread.read(account.id, room_ids.map { |id| Unread.room_scope(id) })
    badges, missing = split_present(read, room_ids) { |id| Unread.room_scope(id) }
    backfill(account, missing, "Room", room_cursor_join(account.id)) { |id, b| badges[id] = b }
    badges
  end

  def read_conversation_badges(account, conversation_ids)
    return {} if conversation_ids.empty?

    read = Unread.read(account.id, conversation_ids.map { |id| Unread.conv_scope(id) })
    badges, missing = split_present(read, conversation_ids) { |id| Unread.conv_scope(id) }
    join = "LEFT JOIN conversation_participants cur ON cur.conversation_id = messages.messageable_id " \
           "AND cur.account_id = #{account.id.to_i}"
    backfill(account, missing, "Conversation", join) { |id, b| badges[id] = b }
    badges
  end

  # Aliased `cur` so #backfill's COALESCE(cur.last_read_message_id, 0) is uniform
  # across rooms and conversations. The room_read is bound to the membership of the
  # room's OWN channel for this account (scalar subquery, unique on
  # (account_id, channel_id)) — so a stray room_read owned by a different channel's
  # membership can never be matched. account_id is integer-coerced (no injection).
  def room_cursor_join(account_id)
    "INNER JOIN rooms r ON r.id = messages.messageable_id " \
      "LEFT JOIN room_reads cur ON cur.room_id = messages.messageable_id " \
      "AND cur.membership_id = (SELECT m.id FROM memberships m " \
      "WHERE m.channel_id = r.channel_id AND m.account_id = #{account_id.to_i})"
  end

  # Split a batched Unread.read into present badges and the ids whose key was cold.
  def split_present(read, ids)
    badges = {}
    missing = []
    ids.each do |id|
      r = read[yield(id)]
      r[:present] ? (badges[id] = { count: r[:count], mentions: r[:mentions] }) : (missing << id)
    end
    [ badges, missing ]
  end

  # General-count backfill for cold scopes: one grouped count (messages newer than
  # the cursor via the LEFT JOIN) + one grouped MAX(id), then re-seed Redis. seen
  # is set to the latest id so the next bump can't double-count. Mentions stay 0
  # (no DB source).
  def backfill(account, ids, type, cursor_join)
    return if ids.empty?

    counts = Message.kept.where(messageable_type: type, messageable_id: ids)
                    .joins(cursor_join)
                    .where("messages.id > COALESCE(cur.last_read_message_id, 0)")
                    .merge(thread_filter(type))
                    .group(:messageable_id).count
    latest = Message.where(messageable_type: type, messageable_id: ids)
                    .group(:messageable_id).maximum(:id)
    scope_for = type == "Room" ? :room_scope : :conv_scope
    ids.each do |id|
      count = counts[id] || 0
      Unread.seed(account.id, Unread.public_send(scope_for, id), count: count, seen: latest[id] || 0)
      yield id, { count: count, mentions: 0 }
    end
  end

  # THREADS-3: room thread replies are excluded from the room's main unread, so the
  # cold-key backfill COUNT must match the hot-path guard in FanOutUnreadJob (which
  # skips replies). Rooms → only roots (parent_message_id IS NULL); Conversations have
  # no threads this phase, so no filter. Keeping both sides identical prevents the badge
  # from drifting when a Redis key is evicted and rebuilt from the DB.
  def thread_filter(type)
    type == "Room" ? Message.where(parent_message_id: nil) : Message.all
  end

  def read_scopes(account_id, scopes)
    Unread.read(account_id, scopes).values.map { |r| { count: r[:count], mentions: r[:mentions] } }
  end
end
