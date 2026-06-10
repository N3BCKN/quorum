# Channel danger zone — critical, OWNER-ONLY operations. Admin::BaseController
# already gates the namespace to manage? (owner OR admin); each action here
# ADDITIONALLY authorizes an owner-only policy method, and every mutating action is
# re-authenticated: the owner must re-enter their password AND type the channel name.
class Admin::DangerZoneController < Admin::BaseController
  # Re-auth here calls account.authenticate (bcrypt) on every attempt. Throttle so a
  # hijacked owner session can't brute-force the owner's password against this
  # endpoint. Keyed by account (not IP — users may share an egress IP). Generous
  # enough never to bite a human confirming an operation.
  rate_limit to: 10, within: 1.minute,
             by: -> { "danger_zone:#{current_account&.id}:#{params[:channel_id]}" },
             with: -> { redirect_to channel_admin_settings_path(params[:channel_id]), alert: "Too many attempts. Try again in a minute." },
             only: [ :rename, :archive, :unarchive ],
             store: Rails.application.config.x.rate_limit_store

  before_action :verify_reauth, only: [ :rename, :archive, :unarchive ]

  # The danger zone is rendered inside the Settings tab; this just lands there.
  def show
    redirect_to channel_admin_settings_path(@channel)
  end

  def rename
    authorize! @channel, to: :rename?

    if @channel.update(name: params.require(:channel).permit(:name)[:name])
      redirect_to channel_admin_settings_path(@channel), notice: "Channel renamed."
    else
      redirect_to channel_admin_settings_path(@channel), alert: @channel.errors.full_messages.to_sentence
    end
  end

  def archive
    authorize! @channel, to: :archive?
    @channel.update!(archived_at: Time.current)
    redirect_to channel_admin_settings_path(@channel), notice: "Channel archived. It is now read-only."
  end

  def unarchive
    authorize! @channel, to: :unarchive?
    @channel.update!(archived_at: nil)
    redirect_to channel_admin_settings_path(@channel), notice: "Channel restored."
  end

  private

  # Re-authentication for a critical operation: correct owner password AND the
  # channel name typed exactly. Both are required; neither alone is sufficient.
  # PHASE 3 SEAM: an email-confirmation factor will be ANDed in here once the
  # confirmable flow exists (e.g. `&& confirmed_via_email_link?`).
  def verify_reauth
    password_ok = current_account.password_digest? &&
                  current_account.authenticate(params[:confirm_password].to_s)
    name_ok = params[:confirm_name].to_s.strip == @channel.name

    return if password_ok && name_ok

    # One generic message for both factors: distinct errors would confirm a correct
    # password independently of the name (a confirmation oracle that weakens re-auth).
    redirect_to channel_admin_settings_path(@channel),
                alert: "Re-authentication failed — check your password and the channel name."
  end
end
