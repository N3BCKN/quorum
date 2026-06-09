class MessagePolicy < ApplicationPolicy
  # Reading and writing messages in a room is gated by the SAME rule as entering
  # the room — delegate to RoomPolicy#show? so room access has a single source of
  # truth (never re-check ranks inline here).
  def index?
    allowed_to?(:show?, record.messageable)
  end

  # Posting a NEW message. In a ROOM the room's post_policy decides (RoomPolicy#post?,
  # which itself requires show?); in a DM it stays the same rule as reading
  # (ConversationPolicy#show? — participant-only). Single source of truth in the
  # messageable policy — never re-check post_policy/ranks inline.
  def create?
    return allowed_to?(:show?, record.messageable) unless record.messageable.is_a?(Room)

    allowed_to?(:post?, record.messageable)
  end

  # Reacting is gated by reading access, EXCEPT a locked room is read-only
  # (RoomPolicy#engage?). DMs have no posting modes, so plain show?.
  def react?
    return allowed_to?(:show?, record.messageable) unless record.messageable.is_a?(Room)

    allowed_to?(:engage?, record.messageable)
  end

  # Edit: ONLY the author edits their own message, and never one already deleted.
  # Editing someone else's words is dangerous, so even a channel moderator/admin
  # cannot edit — they may delete (destroy?), not rewrite. In a ROOM, a locked
  # room is read-only so no one edits (RoomPolicy#engage?).
  def update?
    return false unless allowed_to?(:show?, record.messageable)
    return false if record.deleted?
    return false if record.messageable.is_a?(Room) && !allowed_to?(:engage?, record.messageable)

    author?
  end

  # Soft delete: in a ROOM a channel moderator/admin/owner removes anyone's
  # (RoomPolicy#moderate?) — even in a locked room, so leaders can still clean up
  # a closed discussion. The author removes their own UNLESS the room is locked
  # (frozen/read-only). DMs have no roles/modes, so author-only.
  def destroy?
    return false unless allowed_to?(:show?, record.messageable)
    return true if record.messageable.is_a?(Room) && allowed_to?(:moderate?, record.messageable)
    return false if record.messageable.is_a?(Room) && record.messageable.post_policy_locked?

    author?
  end

  private

  def author?
    account.present? && record.author_id == account.id
  end
end
