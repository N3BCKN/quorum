# Dismisses the one-time channel welcome banner for the CURRENT member.
#
# Authorization boundary: the membership is looked up scoped to current_account, so
# a request can only ever touch the requester's own welcomed_at — there is no other
# member's row to reach, hence no Action Policy (and nothing for one to gate).
class ChannelWelcomesController < ApplicationController
  # Self data, no record to authorize: the membership is found scoped to
  # current_account (no tamperable id in params), so there is no foreign row a
  # policy could gate. Satisfies ApplicationController's verify_authorized.
  skip_verify_authorized only: :update

  def update
    channel = Channel.find_by!(slug: params[:channel_id])
    membership = channel.memberships.status_active.find_by(account_id: current_account.id)
    return head :not_found unless membership

    # Idempotent: once welcomed_at is set, re-dismissing is a no-op.
    membership.update!(welcomed_at: Time.current) if membership.welcomed_at.nil?

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.remove(ChannelWelcomeBannerComponent.dom_id(membership))
      end
      format.html { redirect_back fallback_location: channel_path(channel) }
    end
  end
end
