# Out-of-band security alerts to the account owner about sensitive auth events, so a
# stolen credential is noticed even when the attacker controls the session. Delivered
# via deliver_later (never blocks the request).
class SecurityNotificationMailer < ApplicationMailer
  # A 2FA recovery (backup) code was just consumed to sign in. If it wasn't the owner,
  # their password is likely compromised. @remaining is read at send time so it
  # reflects the post-consumption count.
  def recovery_code_used
    @account = params[:account]
    @remaining = @account.unused_recovery_codes.count
    mail(to: @account.email, subject: "A recovery code was used to sign in to Quorum")
  end
end
