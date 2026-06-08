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

  # Soft delete: the author removes their own; a channel moderator/admin (or the
  # channel owner) removes anyone's.
  def destroy?
    return false unless allowed_to?(:show?, record.messageable)

    author? || channel_moderator_or_admin?
  end

  private

  def channel
    record.messageable.channel
  end

  def author?
    account.present? && record.author_id == account.id
  end

  def current_membership
    return @current_membership if defined?(@current_membership)

    @current_membership = account && channel.memberships.status_active.find_by(account_id: account.id)
  end

  def channel_moderator_or_admin?
    return true if account.present? && channel.owner_id == account.id

    current_membership&.moderator? || current_membership&.admin?
  end
end
