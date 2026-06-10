# The authorized recipients of a message — the SINGLE source of truth for "who is
# on the receiving end". Used by FanOutUnreadJob (who gets an unread bump) AND by
# ResolveMentions (who can be @-mentioned). Sharing this boundary is the security
# guarantee: you can never mention someone the fan-out wouldn't reach, i.e. someone
# without access to the room/conversation.
#
# Returns recipient account_ids, ALWAYS excluding the author. Room recipients are
# active (non-banned) members whose rank clears the room's min_role gate
# (RoomPolicy#show? semantics); conversation recipients are the other participants.
module MessageRecipients
  module_function

  def for(message)
    ids = case message.messageable
    when Room then room_ids(message.messageable, message.author_id)
    when Conversation then conversation_ids(message.messageable, message.author_id)
    else return []
    end
    # Directed contact only: drop anyone who has blocked the author, so a blocked
    # user's @-pings, unread bumps and emails never reach the blocker. The message
    # itself still renders in the room (the room broadcast is untouched).
    exclude_blockers(ids, message.author_id)
  end

  def room_ids(room, author_id)
    scope = room.channel.memberships.status_active.where.not(account_id: author_id)
    scope = scope.where("role >= ?", Room.min_roles[room.min_role]) if room.min_role
    scope.pluck(:account_id)
  end

  def conversation_ids(conversation, author_id)
    conversation.conversation_participants
                .where.not(account_id: author_id)
                .pluck(:account_id)
  end

  # Remove recipients who have blocked the author. One indexed query on
  # blocked_account_id (the message fan-out hot path); a no-op when nobody blocks.
  def exclude_blockers(ids, author_id)
    return ids if ids.empty?

    blocker_ids = Block.where(blocked_account_id: author_id, blocker_account_id: ids).pluck(:blocker_account_id)
    blocker_ids.empty? ? ids : ids - blocker_ids
  end
end
