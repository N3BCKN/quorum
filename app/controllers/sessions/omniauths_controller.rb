class Sessions::OmniauthsController < ApplicationController
  allow_unauthenticated_access only: [ :passthru, :create, :failure ]
  skip_verify_authorized # OAuth callback, no record to authorize

  # Reached only if the OmniAuth request-phase middleware did not intercept
  # POST /auth/:provider (e.g. provider not configured).
  def passthru
    head :not_found
  end

  def create
    auth = request.env["omniauth.auth"]
    result = OmniauthAuthenticator.new(auth, current_account: current_account).call

    if result.ok?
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
