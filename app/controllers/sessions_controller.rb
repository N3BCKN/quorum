class SessionsController < ApplicationController
  include LoginThrottling

  allow_unauthenticated_access only: [ :new, :create ]
  skip_verify_authorized # session lifecycle, no record to authorize
  layout "plain" # full-bleed sign-in screen, no app chrome

  # Namespaces the per-email failure budget for the PASSWORD step (kept distinct from
  # the TOTP step's budget — see TotpChallengesController).
  LOGIN_FAILURE_SCOPE = "login-failures".freeze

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
      # A valid credential ALWAYS wins the FIRST factor — never let failed guesses on
      # this email lock the real owner out. Clear the password budget HERE (before any
      # 2FA branch), so a 2FA-enabled user's correct-password attempts never count
      # against it. The TOTP step keeps its own separate budget.
      clear_failures(LOGIN_FAILURE_SCOPE, email)

      if account.two_factor_enabled?
        begin_totp_challenge(account)
      else
        start_new_session_for(account)
        redirect_to after_authentication_url
      end
    else
      count = register_failure(LOGIN_FAILURE_SCOPE, email) # nil if the store is unavailable (fail open)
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

  # Correct password but 2FA is on: do NOT start a full session. Hand out a short-
  # lived, signed pending token (no Session row, no :session_id cookie ⇒ zero app
  # access) and send the user to the TOTP challenge. Rotate the Rails session at this
  # anonymous→pending privilege change too (fixation defense), preserving the
  # post-auth return target exactly like start_new_session_for does.
  def begin_totp_challenge(account)
    return_to = session[:return_to_after_authenticating]
    reset_session
    session[:return_to_after_authenticating] = return_to if return_to
    session[:pending_2fa_token] = account.generate_token_for(:totp_challenge)
    redirect_to new_totp_challenge_path
  end

  def too_many_sign_in_attempts
    flash.now[:alert] = "Too many sign-in attempts. Please wait a few minutes and try again."
    render :new, status: :too_many_requests
  end
end
