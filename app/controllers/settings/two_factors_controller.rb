# Two-factor (TOTP) enrollment & management for the signed-in account.
#
# Enrollment is two-phase so the account is never half-protected:
#   new     → generate a CANDIDATE secret (kept in the session, NOT on the account)
#             and show the QR / manual key.
#   create  → confirm the candidate with a code (TwoFactor::Enable persists the
#             secret + mints recovery codes) and show the codes ONCE. Still inactive.
#   activate → the user acknowledges saving the codes → totp_enabled_at is set → on.
# Disable re-authenticates with the current password (danger-zone pattern) and wipes
# all 2FA state.
class Settings::TwoFactorsController < Settings::BaseController
  include PasswordReauthThrottling

  SETUP_SECRET_KEY = :totp_setup_secret
  REAUTH_FAILURE_SCOPE = "twofa-reauth".freeze

  # Coarse per-account gate on the disable re-auth (bounds bcrypt cost / brute force
  # of the password by a hijacked session). The per-account failure budget below is
  # the tight gate.
  rate_limit to: 10, within: 3.minutes,
             by: -> { current_account&.id },
             with: -> { too_many_reauth_attempts },
             store: Rails.application.config.x.rate_limit_store,
             only: :destroy

  def show
    authorize! @account, to: :manage_two_factor?
  end

  def new
    authorize! @account, to: :manage_two_factor?
    return redirect_to settings_two_factor_path if enrollment_blocked?

    @secret = Account.generate_totp_secret
    session[SETUP_SECRET_KEY] = @secret
    build_provisioning
  end

  def create
    authorize! @account, to: :manage_two_factor?
    return redirect_to settings_two_factor_path if enrollment_blocked?

    @secret = session[SETUP_SECRET_KEY]
    if @secret.blank?
      return redirect_to new_settings_two_factor_path, alert: "Your setup session expired. Start again."
    end

    enable = TwoFactor::Enable.new(account: @account, secret: @secret, code: params[:code])
    if enable.call
      session.delete(SETUP_SECRET_KEY)
      @recovery_codes = enable.recovery_codes
      render :recovery_codes # show-once, then PATCH activate
    else
      flash.now[:alert] = enable.error
      build_provisioning
      render :new, status: :unprocessable_entity
    end
  end

  # The user confirms they saved their recovery codes → activate. Guarded so it can
  # only flip on a confirmed-but-not-yet-active enrollment.
  def activate
    authorize! @account, to: :manage_two_factor?

    if @account.totp_secret.present? && !@account.two_factor_enabled? && @account.recovery_codes.exists?
      @account.update!(totp_enabled_at: Time.current)
      redirect_to settings_two_factor_path, notice: "Two-factor authentication is on."
    else
      redirect_to settings_two_factor_path
    end
  end

  # Disable — re-authenticate with the current password (a 2FA account always has
  # one), then wipe every trace so a future re-enrollment starts clean.
  def destroy
    authorize! @account, to: :manage_two_factor?

    case reauthenticate(@account, current_password, REAUTH_FAILURE_SCOPE)
    when :throttled
      return too_many_reauth_attempts
    when :invalid
      flash.now[:alert] = "That password is incorrect."
      return render :show, status: :unprocessable_entity
    end

    @account.transaction do
      @account.recovery_codes.delete_all
      @account.update!(totp_secret: nil, totp_enabled_at: nil, last_totp_step: nil)
    end
    redirect_to settings_two_factor_path, notice: "Two-factor authentication is off."
  end

  private

  def too_many_reauth_attempts
    flash.now[:alert] = "Too many attempts. Please wait a few minutes and try again."
    render :show, status: :too_many_requests
  end

  # Enrollment is only meaningful for an account that signs in with a password, and
  # only when 2FA isn't already active.
  def enrollment_blocked?
    !@account.password_digest? || @account.two_factor_enabled?
  end

  def build_provisioning
    uri = @account.totp_provisioning_uri(@secret)
    @qr_svg = RQRCode::QRCode.new(uri).as_svg(viewbox: true, use_path: true)
                            .sub(/\A<\?xml.*?\?>/, "") # drop XML prolog for inline embedding
  end

  def current_password = params.dig(:account, :current_password).to_s
end
