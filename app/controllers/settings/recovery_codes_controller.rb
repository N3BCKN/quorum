# Regenerate the account's 2FA recovery codes. Re-authenticated with the current
# password (danger-zone pattern) since it invalidates every existing code, and the
# re-auth is throttled per account (a hijacked session must not brute-force the
# password here). Only available while 2FA is active.
class Settings::RecoveryCodesController < Settings::BaseController
  include PasswordReauthThrottling

  REAUTH_FAILURE_SCOPE = "recovery-regen".freeze

  rate_limit to: 10, within: 3.minutes,
             by: -> { current_account&.id },
             with: -> { too_many_reauth_attempts },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  def create
    authorize! @account, to: :manage_two_factor?

    return redirect_to settings_two_factor_path unless @account.two_factor_enabled?

    case reauthenticate(@account, current_password, REAUTH_FAILURE_SCOPE)
    when :throttled
      return too_many_reauth_attempts
    when :invalid
      flash.now[:alert] = "That password is incorrect."
      return render "settings/two_factors/show", status: :unprocessable_entity
    end

    regenerate = TwoFactor::RegenerateRecoveryCodes.new(account: @account)
    regenerate.call
    @recovery_codes = regenerate.recovery_codes
    render "settings/two_factors/recovery_codes"
  end

  private

  def too_many_reauth_attempts
    flash.now[:alert] = "Too many attempts. Please wait a few minutes and try again."
    render "settings/two_factors/show", status: :too_many_requests
  end

  def current_password = params.dig(:account, :current_password).to_s
end
