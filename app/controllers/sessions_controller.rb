class SessionsController < ApplicationController
  allow_unauthenticated_access only: [ :new, :create ]
  skip_verify_authorized # session lifecycle, no record to authorize
  layout "plain" # full-bleed sign-in screen, no app chrome

  def new
  end

  def create
    account = Account.find_by(email: params[:email].to_s.strip.downcase)

    if account&.password_digest.present? && account.authenticate(params[:password])
      start_new_session_for(account)
      redirect_to after_authentication_url
    else
      flash.now[:alert] = "Invalid email or password."
      render :new, status: :unprocessable_entity
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, notice: "Signed out."
  end
end
