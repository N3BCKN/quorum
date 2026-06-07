# Issues an invitation for a Channel and, for email invites, enqueues the mail.
#
# Mode is decided by `email`: present => single-use email invite (scoped, mailed);
# blank => multi-use shareable link invite (no mail). The raw token is produced
# by Invitation.issue and only the digest is persisted — so the mailer is handed
# the raw token explicitly (it can never be recovered from the saved record for an
# email invite).
class CreateInvitation
  attr_reader :invitation, :raw_token, :error

  def initialize(channel:, inviter:, email: nil, max_uses: nil, expires_in: nil)
    @channel = channel
    @inviter = inviter
    @email = email
    @max_uses = max_uses
    @expires_in = expires_in
  end

  def call
    @invitation, @raw_token = Invitation.issue(
      channel: @channel,
      inviter: @inviter,
      email: @email,
      max_uses: @max_uses,
      expires_in: @expires_in
    )

    if @invitation.save
      deliver_email if @invitation.email_invite?
      true
    else
      @error = @invitation.errors.full_messages.to_sentence
      false
    end
  end

  private

  def deliver_email
    InvitationMailer.with(invitation: @invitation, raw_token: @raw_token)
                    .channel_invite
                    .deliver_later
  end
end
