class AccountPolicy < ApplicationPolicy
  # Settings actions always operate on the signed-in Account's own record.
  def update_profile? = own_record?
  def update_password? = own_record?
  def update_notifications? = own_record?
  def manage_identities? = own_record?
  def manage_sessions? = own_record?

  # A profile (full page + popover card fragment) is viewable by the account
  # itself or by anyone who shares an active Channel — the same rule as #avatar?.
  # Gating both the page and the card on this stops account-wide profile/status
  # enumeration across unrelated accounts, and keeps the data a profile reveals
  # (status, shared channels) a subset of what shared channel rosters already see.
  def show?
    return false if account.blank?
    return true if record == account

    shares_active_channel?
  end

  # An avatar is viewable by the account itself or by anyone who shares an active
  # Channel membership with it — not by every signed-in user. This mirrors the
  # Message-image rule (visibility follows shared membership) and prevents
  # account-wide avatar enumeration across unrelated accounts.
  def avatar?
    return false if account.blank?
    return true if record == account

    shares_active_channel?
  end

  # Starting a DM is allowed only with someone you share an *active* Channel
  # membership with — the same visibility rule as #avatar?. This keeps a DM's
  # presence/status audience a subset of the channel rosters that already see it,
  # and stops unsolicited DM threads (spam/harassment) to strangers by account id.
  # Never a self-DM.
  def direct_message?
    return false if account.blank? || record == account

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
