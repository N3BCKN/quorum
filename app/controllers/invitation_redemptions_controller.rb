# Public invitation redemption.
#
# The token is the authorization here: the visitor is (by definition) not yet a
# member of the private channel, so there is no record ChannelPolicy could grant
# them. Authorizing the channel would fail-closed and block every invite — so we
# skip policy verification and let AcceptInvitation be the gatekeeper.
#
# `show` is public (an anonymous visitor must be able to land on the page and be
# sent to sign in / register). `create` keeps the default require_authentication —
# that is the clean trigger; an anonymous Accept never happens because the page
# only renders the Accept button to a signed-in visitor.
class InvitationRedemptionsController < ApplicationController
  allow_unauthenticated_access only: :show
  skip_verify_authorized

  before_action :set_invitation

  def show
    # Keep the bearer token out of Referer headers sent to third-party assets.
    response.set_header("Referrer-Policy", "no-referrer")

    if @invitation.nil? || !@invitation.redeemable?
      return render :show, status: :gone
    end

    # Anonymous visitor: remember where to return after they authenticate, so
    # both login and registration bounce back to this landing page.
    session[:return_to_after_authenticating] = request.url unless authenticated?
  end

  def create
    service = AcceptInvitation.new(token: params[:token], account: current_account)

    if service.call
      redirect_to service.membership.channel, notice: "You joined ##{service.membership.channel.name}."
    else
      flash.now[:alert] = service.error
      @invitation = service.invitation
      render :show, status: :unprocessable_entity
    end
  end

  private

  def set_invitation
    @invitation = Invitation.find_by(token_digest: Invitation.digest_for(params[:token]))
  end
end
