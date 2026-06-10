# Invitation management panel for a Channel. Issuing/revoking invitations is
# channel administration, so every action authorizes against the channel's
# ChannelPolicy#manage? (owner or channel admin) — the single source of truth.
class InvitationsController < ApplicationController
  layout "admin" # renders inside the shared admin panel chrome (tab bar)
  # Email-trust gate: an unconfirmed email must not be able to send invitations
  # (which trigger outbound mail in this account's name). SOFT policy — runs before
  # set_channel/rate_limit; it acts on Current.account only.
  before_action :require_confirmed_email, only: [ :create ]
  before_action :set_channel

  # Throttle issuance per admin: email invites trigger outbound mail, so an
  # over-eager (or compromised) admin must not be able to fan out unbounded
  # messages to arbitrary addresses. Keyed by account, not IP (admins may share
  # an egress IP). Declared after :set_channel so @channel is available to `with`.
  rate_limit to: 20, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { redirect_to channel_invitations_path(@channel), alert: "You're creating invitations too quickly. Please wait a moment and try again." },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  # Hourly volume cap on top of the per-minute burst above. The burst limit alone
  # still permits a sustained ~1200 invites/hour — far too many outbound mails — so
  # this second limit bounds the mail-spam volume an account can fan out over time.
  # Distinct `name:` keeps its counter separate from the burst limit's.
  rate_limit to: 30, within: 1.hour, name: "hourly",
             by: -> { current_account&.id },
             with: -> { redirect_to channel_invitations_path(@channel), alert: "You've sent a lot of invitations recently. Please wait a while before sending more." },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  def index
    authorize! @channel, to: :manage?
    @invitations = @channel.invitations.active.order(created_at: :desc).includes(:inviter)
  end

  def create
    authorize! @channel, to: :manage?
    service = CreateInvitation.new(
      channel: @channel,
      inviter: current_account,
      email: invitation_params[:email].presence,
      max_uses: invitation_params[:max_uses].presence
    )

    if service.call
      notice = service.invitation.email_invite? ?
        "Invitation sent to #{service.invitation.email}." :
        "Invite link created."
      redirect_to channel_invitations_path(@channel), notice: notice
    else
      redirect_to channel_invitations_path(@channel), alert: service.error
    end
  end

  def destroy
    authorize! @channel, to: :manage?
    @channel.invitations.find(params[:id]).destroy
    redirect_to channel_invitations_path(@channel), notice: "Invitation revoked."
  end

  private

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def invitation_params
    params.fetch(:invitation, {}).permit(:email, :max_uses)
  end
end
