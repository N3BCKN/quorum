class AccountPolicy < ApplicationPolicy
  # Settings actions always operate on the signed-in Account's own record.
  def update_profile? = own_record?
  def update_password? = own_record?
  def update_notifications? = own_record?
  def manage_identities? = own_record?
  def manage_sessions? = own_record?
  def manage_two_factor? = own_record?
  def manage_api_tokens? = own_record?

  # Blocking acts on the viewer's OWN list (the controller only ever touches
  # current_account.blocks_made — self-only is structural). You may block/unblock
  # any account other than yourself; the blocked-users list is yours alone.
  def block? = account.present? && record != account
  def unblock? = account.present? && record != account
  def view_blocked_users? = own_record?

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

  # The banner follows the same visibility rule as the avatar and the profile page:
  # the account itself, or anyone sharing an active channel with it.
  def banner?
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
    # One-directional block: if the TARGET (record) has blocked the viewer
    # (account), the viewer can't open a DM with them. This also drives the
    # Message-button visibility, so a blocked viewer simply doesn't see it — the
    # block stays one-way (the blocker can still DM the blocked: record.blocking?
    # is false in that direction).
    return false if record.blocking?(account)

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
