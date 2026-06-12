# Re-authentication (current-password confirmation) for sensitive settings actions,
# with a per-ACCOUNT failure budget. These actions run inside an authenticated
# session, so the threat is a hijacked session (stolen cookie) whose holder does NOT
# know the password trying to brute-force it — e.g. to turn off 2FA. The budget,
# keyed by account id and cleared on success, bounds that. Pairs with a coarse
# per-account `rate_limit` declared on the controller.
module PasswordReauthThrottling
  extend ActiveSupport::Concern
  include LoginThrottling

  private

  # Returns :ok, :invalid, or :throttled. `authenticate` is false for a blank/incorrect
  # password (and for a nil digest), so the check itself is non-bypassable.
  def reauthenticate(account, password, scope)
    if account.authenticate(password)
      clear_failures(scope, account.id)
      :ok
    else
      count = register_failure(scope, account.id)
      count && count > LoginThrottling::MAX_LOGIN_FAILURES ? :throttled : :invalid
    end
  end
end
