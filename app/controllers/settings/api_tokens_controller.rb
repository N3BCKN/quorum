# Personal API token management (self-service). Listing/revoking are scoped through
# @account.api_tokens, so a foreign token id is never in scope (find -> 404) — that
# structural scoping plus AccountPolicy#manage_api_tokens? keeps this self-only.
#
# Minting a token is the sensitive op: it is re-authenticated with the current
# password (danger-zone pattern) and the re-auth is throttled per account (a hijacked
# session must not brute-force the password here). Revoking needs no re-auth — like
# GitHub, only creation is gated.
class Settings::ApiTokensController < Settings::BaseController
  include PasswordReauthThrottling

  REAUTH_FAILURE_SCOPE = "api-token-create".freeze

  # Preset expiry choices offered in the UI (label => days; nil = never). 90 days is
  # the suggested default, but expiry is never forced.
  EXPIRY_PRESETS = { "30" => 30, "60" => 60, "90" => 90, "never" => nil }.freeze

  rate_limit to: 10, within: 3.minutes,
             by: -> { current_account&.id },
             with: -> { too_many_reauth_attempts },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  def index
    authorize! @account, to: :manage_api_tokens?
    @api_tokens = @account.api_tokens.order(created_at: :desc)
  end

  def new
    authorize! @account, to: :manage_api_tokens?
    @api_token = @account.api_tokens.new(scopes: [ "read" ])
  end

  def create
    authorize! @account, to: :manage_api_tokens?

    case reauthenticate(@account, current_password, REAUTH_FAILURE_SCOPE)
    when :throttled
      return too_many_reauth_attempts
    when :invalid
      @api_token = @account.api_tokens.new(new_token_attributes)
      flash.now[:alert] = "That password is incorrect."
      return render :new, status: :unprocessable_entity
    end

    @api_token, @raw_token = ApiToken.issue(
      account: @account,
      name: params.dig(:api_token, :name),
      scopes: selected_scopes,
      expires_at: selected_expires_at
    )

    if @api_token.save
      render :created
    else
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    authorize! @account, to: :manage_api_tokens?
    @account.api_tokens.find(params[:id]).revoke!
    redirect_to settings_api_tokens_path, notice: "Token revoked."
  end

  private

  def too_many_reauth_attempts
    @api_token ||= @account.api_tokens.new(new_token_attributes)
    flash.now[:alert] = "Too many attempts. Please wait a few minutes and try again."
    render :new, status: :too_many_requests
  end

  def current_password = params.dig(:api_token, :current_password).to_s

  # Only read/write are ever accepted; anything else is dropped here (the model
  # validates again as a backstop).
  def selected_scopes
    Array(params.dig(:api_token, :scopes)) & ApiToken::SCOPES
  end

  def selected_expires_at
    days = EXPIRY_PRESETS.fetch(params.dig(:api_token, :expires_in).to_s, 90)
    days&.days&.from_now
  end

  # Re-populate the form (name + scopes) after a failed create, without the password.
  def new_token_attributes
    { name: params.dig(:api_token, :name), scopes: selected_scopes.presence || [ "read" ] }
  end
end
