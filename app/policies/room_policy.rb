class RoomPolicy < ApplicationPolicy
  # Access a room: must be an active (non-banned) member of the channel whose
  # rank clears the room's min_role gate.
  def show?
    member? && role_satisfies_min_role?
  end

  # Room management (add / edit / delete / reorder / set min_role) is owner- or
  # channel-admin-only. Single source of truth — never inline a rank check.
  def new? = manage?
  def create? = manage?
  def edit? = manage?
  def update? = manage?
  def destroy? = manage?
  def reorder? = manage?

  # Fire an @everyone (whole-channel) mention from this room. Restricted to those who
  # LEAD the channel — owner, admin, or moderator — never a plain member. @here (room
  # scope) only needs show?, so it isn't gated here. This is the single source of truth
  # the composer autocomplete and the send path both consult; never re-check ranks inline.
  def mention_everyone?
    return false unless show?

    leads_channel?
  end

  # Post a NEW message. everyone → any room member; restricted → channel
  # leadership only (announcement room); locked → no one (closed). show? is a
  # prerequisite. Single source of truth for MessagePolicy#create? and the
  # composer's visibility — never re-check post_policy/ranks inline.
  def post?
    return false unless show?
    return false if channel.archived? # archived channel is fully read-only

    case record.post_policy
    when "everyone"   then true
    when "restricted" then leads_channel?
    when "locked"     then false
    else false
    end
  end

  # Engage with EXISTING messages (react / edit-own / delete-own). Frozen only
  # when the room is locked (read-only, closed discussion); everyone & restricted
  # leave engagement untouched. Single source of truth for the MessagePolicy
  # react?/update?/destroy? gates — never inline the locked check.
  def engage?
    show? && !record.post_policy_locked? && !channel.archived?
  end

  # Moderate messages in this room: soft-delete anyone's message. Channel
  # leadership only — owner, admin, or moderator (a plain member moderates
  # nothing). Single source of truth for both MessagePolicy#destroy? enforcement
  # and the page-load flag that reveals the Delete control; never inline a rank check.
  def moderate?
    return false unless show?
    return false if channel.archived? # archived channel is fully read-only

    leads_channel?
  end

  # Sidebar listing: rooms of THIS channel the account is allowed to enter.
  # The channel is supplied via scope_options so the role comparison stays inside
  # the policy (never inline in the controller/view).
  relation_scope do |scope, channel:|
    membership = account && channel.memberships.status_active.find_by(account_id: account.id)
    next scope.none unless membership

    scope.accessible_by_level(Membership.roles[membership.role]).order(:position)
  end

  private

  def channel
    record.channel
  end

  # Only ACTIVE memberships grant access; banned memberships must not satisfy
  # member?/channel_admin?.
  def current_membership
    return @current_membership if defined?(@current_membership)

    @current_membership = account && channel.memberships.status_active.find_by(account_id: account.id)
  end

  def member?
    current_membership.present?
  end

  def owner?
    account.present? && channel.owner_id == account.id
  end

  def channel_admin?
    current_membership&.admin?
  end

  # Channel leadership: owner, admin, or moderator (never a plain member).
  # Shared by moderate?, mention_everyone?, and post? (restricted).
  def leads_channel?
    owner? || current_membership&.admin? || current_membership&.moderator?
  end

  def manage?
    return false if channel.archived? # no new/edited/reordered rooms while archived

    owner? || channel_admin?
  end

  def role_satisfies_min_role?
    return false unless current_membership
    return true if record.min_role.nil?

    Membership.roles[current_membership.role] >= Room.min_roles[record.min_role]
  end
end
