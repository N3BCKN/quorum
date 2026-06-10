# Sends the email-confirmation link. Mirrors InvitationMailer: the mailer mints the
# token from the account (Rails 8 generates_token_for — it is never stored) and
# builds the confirmation URL. Delivered via deliver_later (queue :mailers).
class EmailConfirmationMailer < ApplicationMailer
  def confirm
    @account = params[:account]
    token = @account.generate_token_for(:email_confirmation)
    @confirm_url = email_confirmation_url(token: token)

    mail(to: @account.email, subject: "Confirm your email for Quorum")
  end
end
