class ChannelPolicy < ApplicationPolicy
  # Index visibility: public channels, plus any private channel the account
  # already belongs to.
  # Archived channels never appear in active lists (rail, workspace picker, search).
  # They remain reachable by direct URL (show? is unchanged) so an owner can restore.
  relation_scope do |scope|
    next scope.visibility_public.active if account.nil?

    joined = scope.joins(:memberships).where(memberships: { account_id: account.id })
    scope.visibility_public.or(scope.where(id: joined.select(:id))).active
  end

  def index? = true

  def show?
    record.visibility_public? || member?
  end

  # Reading the avatar bytes: anyone who can see the channel (mirrors the
  # account_avatars authorizing-controller pattern).
  def avatar? = show?

  # Presence is stricter than show?: a public channel is visible to non-members,
  # but only an active, unbanned member may see WHO is present in it (and thus
  # subscribe to its presence stream).
  def presence? = member?

  def new? = true
  def create? = true

  # Normal settings (avatar, description, visibility) — owner OR channel admin.
  def update? = manage?

  # Danger-zone critical operations are OWNER-ONLY: a non-owner admin or a
  # moderator must NOT reach them. Single source of truth — never inline; the
  # controller additionally enforces re-authentication (password + channel name).
  def rename?    = owner?
  def archive?   = owner? && !record.archived?
  def unarchive? = owner? && record.archived?

  # Hard deletion is disabled in this phase (archive-only). Fail closed so any
  # accidental call is rejected rather than silently allowed.
  def destroy? = false

  # Channel management (settings, member/room admin) is owner- or channel-admin-only.
  # This is the single source of truth — never inline.
  def manage?
    owner? || channel_admin?
  end

  private

  def owner?
    account.present? && record.owner_id == account.id
  end

  # Only ACTIVE memberships grant privileges; banned memberships must not satisfy
  # member?/channel_admin? (or grant access to a private channel).
  def current_membership
    return @current_membership if defined?(@current_membership)

    @current_membership = account && record.memberships.status_active.find_by(account_id: account.id)
  end

  def member?
    current_membership.present?
  end

  def channel_admin?
    current_membership&.admin?
  end
end
