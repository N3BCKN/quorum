class MessagePolicy < ApplicationPolicy
  # Reading and writing messages in a room is gated by the SAME rule as entering
  # the room — delegate to RoomPolicy#show? so room access has a single source of
  # truth (never re-check ranks inline here).
  def index?
    allowed_to?(:show?, record.messageable)
  end

  def create?
    allowed_to?(:show?, record.messageable)
  end

  # Reacting is gated by the SAME rule as reading the message — anyone who can
  # enter the room / see the conversation may react. Delegates to the messageable
  # policy so room access stays the single source of truth (never inline).
  def react?
    allowed_to?(:show?, record.messageable)
  end

  # Edit: ONLY the author edits their own message, and never one already deleted.
  # Editing someone else's words is dangerous, so even a channel moderator/admin
  # cannot edit — they may delete (destroy?), not rewrite.
  def update?
    return false unless allowed_to?(:show?, record.messageable)
    return false if record.deleted?

    author?
  end

  # Soft delete: the author removes their own; in a ROOM a channel
  # moderator/admin/owner removes anyone's. DMs have no roles, so author-only.
  # Moderation is delegated to RoomPolicy#moderate? — single source of truth, and
  # it keeps us off Conversation#channel (which doesn't exist).
  def destroy?
    return false unless allowed_to?(:show?, record.messageable)
    return true if author?

    record.messageable.is_a?(Room) && allowed_to?(:moderate?, record.messageable)
  end

  private

  def author?
    account.present? && record.author_id == account.id
  end
end
