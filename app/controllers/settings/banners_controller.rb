class Settings::BannersController < Settings::BaseController
  def destroy
    authorize! @account, to: :update_profile?
    @account.banner.purge_later
    redirect_to settings_profile_path, notice: "Banner removed."
  end
end
