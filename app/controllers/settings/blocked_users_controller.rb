class Settings::BlockedUsersController < Settings::BaseController
  # The signed-in account's own block list. Self-only: @account is always
  # current_account (Settings::BaseController), never a param. Unblocking reuses
  # the top-level BlocksController#destroy.
  def index
    authorize! @account, to: :view_blocked_users?
    @blocked_accounts = @account.blocked_accounts
                                .order(:account_name)
                                .includes(avatar_attachment: :blob)
  end
end
