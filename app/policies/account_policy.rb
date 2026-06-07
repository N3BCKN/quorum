class AccountPolicy < ApplicationPolicy
  # Settings actions always operate on the signed-in Account's own record.
  def update_profile? = own_record?
  def update_password? = own_record?
  def update_notifications? = own_record?
  def manage_identities? = own_record?

  # An avatar is viewable by the account itself or by anyone who shares an active
  # Channel membership with it — not by every signed-in user. This mirrors the
  # Message-image rule (visibility follows shared membership) and prevents
  # account-wide avatar enumeration across unrelated accounts.
  def avatar?
    return false if account.blank?
    return true if record == account

    shares_active_channel?
  end

  private

  def own_record?
    account.present? && record == account
  end

  # True when the viewer (account) and the target (record) both hold an *active*
  # membership in the same Channel. Single EXISTS query, no rows materialized.
  def shares_active_channel?
    Membership.status_active
              .where(account_id: account.id)
              .where(channel_id: Membership.status_active.where(account_id: record.id).select(:channel_id))
              .exists?
  end
end
