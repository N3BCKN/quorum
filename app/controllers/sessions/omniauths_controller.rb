class Sessions::OmniauthsController < ApplicationController
  allow_unauthenticated_access only: [ :passthru, :create, :failure ]
  skip_verify_authorized # OAuth callback, no record to authorize

  # The callback runs OmniauthAuthenticator (DB lookups, account/identity creation),
  # so cap it per source IP like the password login — the auth path mustn't be an
  # un-throttled way to hammer the app. Unauthenticated here, so IP is the only key.
  rate_limit to: 20, within: 3.minutes,
             by: -> { request.remote_ip },
             with: -> { redirect_to new_session_path, alert: "Too many sign-in attempts. Please wait a few minutes and try again." },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  # Reached only if the OmniAuth request-phase middleware did not intercept
  # POST /auth/:provider (e.g. provider not configured).
  def passthru
    head :not_found
  end

  def create
    auth = request.env["omniauth.auth"]
    result = OmniauthAuthenticator.new(auth, current_account: current_account).call

    if result.ok?
      # Intentionally NO TOTP challenge here, even for a 2FA-enabled account: opt-in
      # 2FA guards ONLY password login. An OAuth sign-in already proves a second
      # factor at the identity provider, and reaching this callback requires a real,
      # un-forgeable provider handshake. Do not "fix" this to gate OAuth on TOTP.
      start_new_session_for(result.account)
      redirect_to after_authentication_url, notice: "Signed in."
    else
      redirect_to new_session_path,
                  alert: "An account already exists for that email. Please sign in first, then connect #{auth["provider"]}."
    end
  end

  def failure
    redirect_to new_session_path, alert: "Authentication failed: #{params[:message] || "unknown error"}."
  end
end
