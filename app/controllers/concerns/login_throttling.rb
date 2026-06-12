# Per-actor failure budget shared by the auth steps (password login and the TOTP
# challenge). It is the tight brute-force gate that the coarse per-IP `rate_limit`
# can't be: keyed by the victim's email (falling back to IP only when no email is
# known), it stops slow, IP-rotating guessing against one account.
#
# `scope` namespaces independent budgets — the password step and the TOTP step use
# DIFFERENT scopes, so exhausting one never locks the other. A successful step
# clears its own budget so a flood of failed guesses can never lock the real owner
# out (the caller is responsible for clearing on success).
module LoginThrottling
  extend ActiveSupport::Concern

  MAX_LOGIN_FAILURES = 5
  LOGIN_FAILURE_WINDOW = 15.minutes

  private

  # Fixed window: the store sets the TTL when the counter is first created and keeps
  # it across increments. Returns the new count, or nil if the store errored (fail
  # open — never block a real user because Redis hiccuped).
  def register_failure(scope, identifier)
    rate_limit_store.increment(failure_key(scope, identifier), 1, expires_in: LOGIN_FAILURE_WINDOW)
  end

  def clear_failures(scope, identifier)
    rate_limit_store.delete(failure_key(scope, identifier))
  end

  # Keyed by normalized identifier so case/whitespace variants share one budget; a
  # blank identifier (never a real account) falls back to IP so it can't pool into
  # one bucket.
  def failure_key(scope, identifier)
    "#{scope}:#{identifier.presence || request.remote_ip}"
  end

  def rate_limit_store
    Rails.application.config.x.rate_limit_store
  end
end
