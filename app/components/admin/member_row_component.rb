# One row in the admin member list: identity, rank, status, and (policy-permitting)
# a rank <select> and a ban/unban control. All gating goes through Action Policy via
# `helpers.allowed_to?` — never an inline rank check.
class Admin::MemberRowComponent < ApplicationComponent
  def initialize(membership:, channel:, online: false)
    @membership = membership
    @channel = channel
    @online = online
  end

  def can_change_role?
    helpers.allowed_to?(:manage_member?, @membership)
  end

  def can_ban?
    helpers.allowed_to?(:ban?, @membership) && @membership.status_active?
  end

  def can_unban?
    helpers.allowed_to?(:unban?, @membership) && @membership.status_banned?
  end

  # Roles this actor may assign to this member, decided by the policy itself.
  # We toggle the desired role in memory (mirroring the controller) on the real
  # persisted record — NOT a dup — because the policy's peer check reads
  # role_in_database, which a dup would lose. A fresh policy per role avoids
  # Action Policy's per-instance result cache returning a stale verdict. The
  # current role is always included so the <select> has a valid selected value.
  def role_options
    original = @membership.role
    grantable = Membership.roles.keys.select do |role|
      @membership.role = role
      MembershipPolicy.new(@membership, account: helpers.current_account).apply(:change_role?)
    end
    (grantable | [ original ]).sort_by { |r| Membership.roles[r] }
  ensure
    @membership.role = original
  end
end
