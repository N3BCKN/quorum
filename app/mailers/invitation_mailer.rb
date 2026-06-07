class InvitationMailer < ApplicationMailer
  # The raw token is passed in explicitly (params[:raw_token]) — it is never
  # stored for an email invite, so it cannot be read back off the record.
  def channel_invite
    @invitation = params[:invitation]
    @channel = @invitation.channel
    @inviter = @invitation.inviter
    @accept_url = invitation_redemption_url(token: params[:raw_token])

    mail(to: @invitation.email, subject: "You've been invited to ##{@channel.name}")
  end
end
