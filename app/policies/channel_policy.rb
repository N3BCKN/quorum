class ChannelPolicy < ApplicationPolicy
  # Index visibility: public channels, plus any private channel the account
  # already belongs to.
  relation_scope do |scope|
    next scope.visibility_public if account.nil?

    joined = scope.joins(:memberships).where(memberships: { account_id: account.id })
    scope.visibility_public.or(scope.where(id: joined.select(:id)))
  end

  def index? = true

  def show?
    record.visibility_public? || member?
  end

  # Presence is stricter than show?: a public channel is visible to non-members,
  # but only an active, unbanned member may see WHO is present in it (and thus
  # subscribe to its presence stream).
  def presence? = member?

  def new? = true
  def create? = true

  def edit? = manage?
  def update? = manage?
  def destroy? = manage?

  # Channel management (rename, change visibility, delete) is owner- or
  # channel-admin-only. This is the single source of truth — never inline.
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
