# The popover hovercard shown when a person (member row / message author) is
# clicked. Operates on the GLOBAL identity: account_name + user-set status, with
# entry points to the full profile and to a DM (existing dedup'd initiation).
# Fetched on click from AccountsController#card — never pre-rendered per row.
class ProfileCardComponent < ApplicationComponent
  def initialize(account:, can_dm:, blocked: false, channel_id: nil)
    @account = account
    @can_dm = can_dm
    @blocked = blocked
    @channel_id = channel_id
  end

  def status_label
    @account.status.to_s.capitalize
  end
end
