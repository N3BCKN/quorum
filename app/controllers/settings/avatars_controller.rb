class Settings::AvatarsController < Settings::BaseController
  def destroy
    authorize! @account, to: :update_profile?
    @account.avatar.purge_later
    redirect_to settings_profile_path, notice: "Photo removed."
  end
end
