class RegistrationsController < ApplicationController
  layout "plain" # full-bleed sign-up screen, no app chrome (mirrors SessionsController)
  allow_unauthenticated_access only: [ :new, :create ]
  skip_verify_authorized # public sign-up, no record to authorize

  def new
    @account = Account.new
  end

  def create
    @account = Account.new(registration_params)

    # Native sign-up requires a password (OAuth-only accounts are created elsewhere).
    if registration_params[:password].blank?
      @account.errors.add(:password, :blank)
      return render :new, status: :unprocessable_entity
    end

    if @account.save
      EmailConfirmationMailer.with(account: @account).confirm.deliver_later
      # SOFT policy: sign them in immediately; the layout banner nags until the
      # email is confirmed, and email-trust actions (creating a channel, sending
      # invitations) are gated until then.
      start_new_session_for(@account)
      redirect_to after_authentication_url, notice: "Welcome! Please confirm your email — we just sent you a link."
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def registration_params
    params.require(:account).permit(:email, :password, :password_confirmation)
  end
end
