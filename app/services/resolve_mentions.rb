# Parses a message body for @handles and persists a Mention row per resolved
# account — at SEND time, synchronously (the cost is a parse + 1 select + 1 insert,
# bounded; both the message broadcast and the unread fan-out then read the durable
# rows). Replaces the temporary inline parsing that used to live in FanOutUnreadJob.
#
# A handle is the GLOBAL Account#account_name (normalized lowercase), NOT the
# per-channel Membership#display_name. Resolution is scoped to the message's
# authorized recipients (MessageRecipients) — a handle pointing at someone who
# isn't a recipient (non-member, banned, rank below the room's min_role, or a
# stranger) is silently ignored, so an @ can never reach or reveal an account
# outside the room/conversation.
module ResolveMentions
  HANDLE = /@([a-z0-9._-]+)/

  module_function

  def call(message)
    body = message.body
    return [] if body.blank?

    handles = body.downcase.scan(HANDLE).flatten.uniq
    return [] if handles.empty?

    candidate_ids = MessageRecipients.for(message)
    return [] if candidate_ids.empty?

    account_ids = Account.where(account_name: handles, id: candidate_ids).pluck(:id)
    return [] if account_ids.empty?

    # insert_all doesn't auto-populate timestamps — set them explicitly.
    now = Time.current
    rows = account_ids.map do |account_id|
      { message_id: message.id, account_id: account_id, created_at: now, updated_at: now }
    end
    # Idempotent: the unique (message_id, account_id) index makes a retry a no-op.
    Mention.insert_all(rows, unique_by: %i[message_id account_id])
    account_ids
  end
end
