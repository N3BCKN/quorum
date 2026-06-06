class MembershipPolicy < ApplicationPolicy
  # An account may edit only its own ACTIVE membership (e.g. its per-channel
  # display_name). A banned membership grants no edit rights.
  def update?
    account.present? && record.account_id == account.id && record.status_active?
  end
end
