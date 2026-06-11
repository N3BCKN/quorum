class MembershipPolicy < ApplicationPolicy
  # An account may edit only its own ACTIVE membership (e.g. its per-channel
  # display_name). A banned membership grants no edit rights.
  def update?
    account.present? && record.account_id == account.id && record.status_active?
  end

  # Favorite/unfavorite is a per-user property of one's OWN active membership.
  # Same rule as #update? — never another account's membership.
  def favorite?
    update?
  end

  # Leave the channel (destroy one's OWN active membership). The channel owner may
  # not leave their own channel — they archive it instead (danger zone) — which
  # also keeps the owner_id FK valid.
  def destroy?
    update? && record.account_id != channel.owner_id
  end

  # Change another member's rank. `record.role` carries the DESIRED role, assigned
  # in-memory by the controller before authorize! (the controller validates it is a
  # real enum value first). Owner has no ceiling; a non-owner actor may only grant
  # strictly BELOW its own level, so only the owner can mint admins.
  def change_role?
    manage_member? && role_within_ceiling?
  end

  # Ban a member: set status banned + create the audit Ban (the service does both).
  def ban?
    manage_member?
  end

  # Lift a ban. Same target rules as any other admin action (the owner is never
  # banned; a banned peer-or-superior admin is off-limits to a non-owner).
  def unban?
    manage_member?
  end

  # The actor may act on this target member at all: owner/admin, never the channel
  # owner, never itself, and (for a non-owner actor) only a member it OUTRANKS by
  # current rank — so admins cannot ban/demote/unban one another; only the owner
  # can. Also gates the role <select> in the view.
  def manage_member?
    manage? && !target_is_owner? && !target_is_self? && outranks_target?
  end

  private

  def channel = record.channel

  # The ACTOR's active membership in this channel (NOT the target `record`).
  # Only ACTIVE memberships grant privileges.
  def current_membership
    return @current_membership if defined?(@current_membership)

    @current_membership = account && channel.memberships.status_active.find_by(account_id: account.id)
  end

  def owner?
    account.present? && channel.owner_id == account.id
  end

  def channel_admin?
    current_membership&.admin?
  end

  def manage?
    owner? || channel_admin?
  end

  def target_is_owner?
    record.account_id == channel.owner_id
  end

  def target_is_self?
    account.present? && record.account_id == account.id
  end

  def role_within_ceiling?
    return true if owner?

    Membership.roles[record.role] < Membership.roles[current_membership.role]
  end

  # A non-owner actor must strictly outrank the target's CURRENT (persisted) rank.
  # change_role? assigns the desired role in memory, so compare against
  # role_in_database — never record.role (which may be the desired value).
  def outranks_target?
    return true if owner?
    return false unless current_membership

    Membership.roles[current_membership.role] > Membership.roles[record.role_in_database]
  end
end
