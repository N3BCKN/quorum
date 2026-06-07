# One active invitation in the management panel. Link invites expose a copy-able
# URL (the raw token is kept in shareable_token for exactly this); email invites
# show the scoped address. Both show remaining uses, expiry, and a revoke action.
class InvitationRowComponent < ApplicationComponent
  def initialize(invitation:, channel:)
    @invitation = invitation
    @channel = channel
  end

  def link?
    @invitation.link_invite?
  end

  def invite_url
    invitation_redemption_url(token: @invitation.shareable_token)
  end

  def uses_label
    "#{@invitation.uses_count} / #{@invitation.max_uses} uses"
  end

  def expiry_label
    "Expires #{@invitation.expires_at.strftime('%b %-d, %Y')}"
  end
end
