# Suggestions for the @-autocomplete: who, in THIS room or conversation, the caller
# may mention. Deliberately mirrors the MessageRecipients boundary (active members
# clearing the room's min_role / conversation participants) so the tooltip can only
# ever surface accounts that ResolveMentions would also accept — it never reveals
# the existence of an account outside the caller's access.
#
# Matches the typed query as a prefix against the GLOBAL Account#account_name and,
# in a room, also the per-channel Membership#display_name (you can find a person by
# the name you see), but the mention always targets the global account_name. The
# caller (`except:`) is excluded — no self-mention. Bounded to LIMIT for the hot
# autocomplete path.
module MentionableMembers
  LIMIT = 8

  Suggestion = Struct.new(:account_name, :display_name, keyword_init: true)

  module_function

  def for(messageable:, query:, except:)
    case messageable
    when Room then room(messageable, query, except)
    when Conversation then conversation(messageable, query, except)
    else []
    end
  end

  def room(room, query, except)
    scope = room.channel.memberships.status_active
                .joins(:account)
                .where.not(account_id: except&.id)
                .where.not(accounts: { account_name: nil })
    scope = scope.where("memberships.role >= ?", Membership.roles[room.min_role.to_s]) if room.min_role

    if query.present?
      # Match the prefix against BOTH the global handle and the per-channel
      # display_name so you can find a person by the name you see (slice requirement).
      # Accepted security note: this lets a member prefix-discover a co-member's
      # account_name by display_name fragments — but that handle is already visible
      # to them via the channel roster and profile cards (AccountPolicy#show?), so it
      # discloses nothing new. Bulk harvesting is capped by the rate limit on the
      # controller and the LIMIT below; the mention TARGET is always account_name.
      like = "#{sanitize_like(query)}%"
      scope = scope.where(
        "accounts.account_name ILIKE :q OR memberships.display_name ILIKE :q", q: like
      )
    end

    scope.order("memberships.display_name")
         .limit(LIMIT)
         .pluck("accounts.account_name", "memberships.display_name")
         .map { |account_name, display_name| Suggestion.new(account_name:, display_name:) }
  end

  def conversation(conversation, query, except)
    scope = conversation.accounts
                        .where.not(id: except&.id)
                        .where.not(account_name: nil)
    scope = scope.where("account_name ILIKE ?", "#{sanitize_like(query)}%") if query.present?

    scope.order(:account_name)
         .limit(LIMIT)
         .pluck(:account_name)
         .map { |account_name| Suggestion.new(account_name:, display_name: nil) }
  end

  # Escape LIKE wildcards so a typed % / _ is matched literally, not as a wildcard.
  def sanitize_like(query)
    ActiveRecord::Base.sanitize_sql_like(query.to_s.strip)
  end
end
