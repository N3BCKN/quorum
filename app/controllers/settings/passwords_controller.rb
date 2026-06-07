class Settings::PasswordsController < Settings::BaseController
  def show
    authorize! @account, to: :update_password?
  end

  def update
    authorize! @account, to: :update_password?

    # Changing an existing password requires proving knowledge of the current one.
    # OAuth-only accounts (no digest yet) may set an initial password without it —
    # this then becomes a counted login method (see Account#login_method_count).
    if @account.password_digest? && !@account.authenticate(current_password)
      @account.errors.add(:current_password, "is incorrect")
      return render :show, status: :unprocessable_entity
    end

    # has_secure_password silently ignores a blank password (no-op), so require it
    # explicitly here rather than letting the form appear to succeed.
    if new_password.blank?
      @account.errors.add(:password, "can't be blank")
      return render :show, status: :unprocessable_entity
    end

    if @account.update(password_params)
      redirect_to settings_password_path, notice: "Password updated."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private

  def current_password = params.dig(:account, :current_password).to_s

  def new_password = params.dig(:account, :password).to_s

  def password_params
    params.require(:account).permit(:password, :password_confirmation)
  end
end
