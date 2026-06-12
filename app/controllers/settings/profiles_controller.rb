class Settings::ProfilesController < Settings::BaseController
  def show
    authorize! @account, to: :update_profile?
  end

  def update
    authorize! @account, to: :update_profile?
    avatar_uploaded = params.dig(:account, :avatar).present?
    banner_uploaded = params.dig(:account, :banner).present?

    if @account.update(profile_params)
      # Variant off the request path — never inline (scalability/CLAUDE.md).
      ProcessAccountAvatarJob.perform_later(@account.id) if avatar_uploaded
      ProcessAccountBannerJob.perform_later(@account.id) if banner_uploaded
      # User-set status overrides technical presence: fan the new effective status
      # out to every channel this account belongs to (off the request path).
      PresenceBroadcastJob.perform_later(@account.id) if @account.saved_change_to_status?
      redirect_to settings_profile_path, notice: "Profile updated."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private

  def profile_params
    params.require(:account).permit(
      :account_name, :status, :avatar, :banner, :bot,
      :bio, :custom_status, :birth_year, :location, :timezone,
      :website_url, :github_url, :linkedin_url
    )
  end
end
