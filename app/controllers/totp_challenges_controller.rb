# The second-factor step of PASSWORD login. The user has already proven the password
# (SessionsController#create) but holds NO session — only a short-lived signed
# :totp_challenge token in the Rails session. This controller turns that token into a
# full session iff a valid TOTP or recovery code is supplied. Until then the user has
# zero app access (no Session row, no :session_id cookie).
class TotpChallengesController < ApplicationController
  include LoginThrottling

  allow_unauthenticated_access only: [ :new, :create ]
  skip_verify_authorized # pre-session step, no record to authorize
  layout "plain"

  # Separate from the password step's budget so neither locks the other.
  TOTP_FAILURE_SCOPE = "totp-failures".freeze

  # Coarse per-IP gate on the verify endpoint (the actor is pre-session, so IP is the
  # only stable key). The per-account budget below is the tight gate.
  rate_limit to: 10, within: 3.minutes,
             by: -> { request.remote_ip },
             with: -> { too_many_totp_attempts },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  def new
    @account = pending_account
    redirect_to new_session_path, alert: "Your sign-in attempt expired. Please sign in again." if @account.nil?
  end

  def create
    @account = pending_account
    return redirect_to new_session_path, alert: "Your sign-in attempt expired. Please sign in again." if @account.nil?

    verification = TwoFactor::VerifyChallenge.new(account: @account, code: params[:code]).call

    if verification
      clear_failures(TOTP_FAILURE_SCOPE, @account.email)
      session.delete(:pending_2fa_token)
      start_new_session_for(@account)
      redirect_to after_authentication_url, notice: "Signed in."
    else
      count = register_failure(TOTP_FAILURE_SCOPE, @account.email) # nil if store down (fail open)
      return too_many_totp_attempts if count && count > MAX_LOGIN_FAILURES

      flash.now[:alert] = "That code is incorrect or expired."
      render :new, status: :unprocessable_entity
    end
  end

  private

  # Resolve the signed pending token into its Account. Returns nil if the token is
  # absent, expired (10-min TTL), or already invalidated (a successful TOTP advanced
  # last_totp_step, changing the token's embedded value).
  def pending_account
    token = session[:pending_2fa_token]
    token && Account.find_by_token_for(:totp_challenge, token)
  end

  def too_many_totp_attempts
    flash.now[:alert] = "Too many attempts. Please wait a few minutes and try again."
    @account ||= pending_account
    render :new, status: :too_many_requests
  end
end
