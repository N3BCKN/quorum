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

  # Pin/unpin (SAME rule both ways — a pin is shared, moderated content). In a ROOM
  # only a channel moderator/admin/owner may pin or unpin (RoomPolicy#moderate?,
  # the same gate that lets them delete anyone's message) — a plain member cannot,
  # even on their own message. In a DM there are no roles, so any participant may
  # (ConversationPolicy#show?). Never pin a tombstone.
  def pin?
    return false unless allowed_to?(:show?, record.messageable)
    return false if record.deleted?
    return allowed_to?(:moderate?, record.messageable) if record.messageable.is_a?(Room)

    allowed_to?(:show?, record.messageable)
  end

  # Save (PRIVATE bookmark): you may save any message you can READ. Same gate as
  # reading — a locked room is still readable, so still saveable. The saved LIST is
  # additionally re-filtered through Message.searchable_by at render, so losing
  # access later hides the message; saving grants no lasting access.
  def save?
    allowed_to?(:show?, record.messageable)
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
