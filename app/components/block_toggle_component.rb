# The Block / Unblock action for a single account, used in the profile hovercard,
# the full profile header, and the Turbo response that flips it in place. Wrapped in
# a stable id (block_toggle_<account.id>) so BlocksController#create/destroy can
# replace it without a full reload.
class BlockToggleComponent < ApplicationComponent
  def initialize(account:, blocked:)
    @account = account
    @blocked = blocked
  end

  def frame_id
    "block_toggle_#{@account.id}"
  end
end
