class RegistrationsController < ApplicationController
  layout "plain" # full-bleed sign-up screen, no app chrome (mirrors SessionsController)
  allow_unauthenticated_access only: [ :new, :create ]
  skip_verify_authorized # public sign-up, no record to authorize

  # Anti-abuse: cap account creation per source IP. Generous enough for a shared
  # office NAT, tight enough to stop bulk/automated sign-up spam.
  rate_limit to: 10, within: 1.hour,
             by: -> { request.remote_ip },
             with: -> { too_many_sign_ups },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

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

  def too_many_sign_ups
    @account = Account.new # the `new` view renders form_with model: @account
    flash.now[:alert] = "Too many sign-up attempts from your network. Please wait and try again."
    render :new, status: :too_many_requests
  end

  def registration_params
    params.require(:account).permit(:email, :password, :password_confirmation)
  end
end
