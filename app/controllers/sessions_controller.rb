class SessionsController < ApplicationController
  allow_unauthenticated_access only: [ :new, :create ]
  skip_verify_authorized # session lifecycle, no record to authorize
  layout "plain" # full-bleed sign-in screen, no app chrome

  # Per-email failure budget (the tight brute-force gate). Counts ONLY failed
  # attempts and is GLOBAL per email — so it stops slow, IP-rotating guessing that
  # the per-IP limit below can't (an attacker rotating IPs evades anything keyed by
  # IP). A valid credential always bypasses it (see #create), so a flood of failed
  # guesses can never lock the real owner out.
  MAX_LOGIN_FAILURES = 5
  LOGIN_FAILURE_WINDOW = 15.minutes

  # Per-IP limit (the coarse credential-stuffing gate). A hard pre-action block is
  # safe here because it's keyed by source IP, not by a victim's email, so it can't
  # be weaponized to deny one account's login. Bounds bcrypt cost per IP, too.
  rate_limit to: 30, within: 3.minutes,
             by: -> { request.remote_ip },
             with: -> { too_many_sign_in_attempts },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  def new
  end

  def create
    email = params[:email].to_s.strip.downcase
    account = Account.find_by(email: email)

    if account&.password_digest.present? && account.authenticate(params[:password])
      # A valid credential ALWAYS wins — never let failed guesses on this email lock
      # the real owner out. Reset the budget so a prior attacker's count is cleared.
      clear_login_failures(email)
      start_new_session_for(account)
      redirect_to after_authentication_url
    else
      count = register_login_failure(email) # nil if the store is unavailable (fail open)
      if count && count > MAX_LOGIN_FAILURES
        too_many_sign_in_attempts
      else
        flash.now[:alert] = "Invalid email or password."
        render :new, status: :unprocessable_entity
      end
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, notice: "Signed out."
  end

  private

  def too_many_sign_in_attempts
    flash.now[:alert] = "Too many sign-in attempts. Please wait a few minutes and try again."
    render :new, status: :too_many_requests
  end

  # Keyed by normalized email so case/whitespace variants share one budget; blank
  # email (never a real account) falls back to IP so it can't pool into one bucket.
  def login_failure_key(email)
    "login-failures:#{email.presence || request.remote_ip}"
  end

  # Fixed window: the store sets the TTL when the counter is first created and keeps
  # it across increments. Returns the new count, or nil if the store errored.
  def register_login_failure(email)
    rate_limit_store.increment(login_failure_key(email), 1, expires_in: LOGIN_FAILURE_WINDOW)
  end

  def clear_login_failures(email)
    rate_limit_store.delete(login_failure_key(email))
  end

  def rate_limit_store
    Rails.application.config.x.rate_limit_store
  end
end
