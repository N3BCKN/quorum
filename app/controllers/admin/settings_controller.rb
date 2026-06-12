# Channel settings tab. Inherits the manage? gate from Admin::BaseController, so
# normal settings (avatar / description / visibility) are editable by the owner OR a
# channel admin. Renaming, archiving and deletion are NOT here — they live in the
# owner-only, re-authenticated Admin::DangerZoneController.
class Admin::SettingsController < Admin::BaseController
  def show
  end

  def update
    avatar_uploaded = params.dig(:channel, :avatar).present?

    if @channel.update(settings_params)
      # Variant generation runs off the request path (CLAUDE.md/scalability).
      ProcessChannelAvatarJob.perform_later(@channel.id) if avatar_uploaded
      redirect_to channel_admin_settings_path(@channel), notice: "Channel settings updated."
    else
      render :show, status: :unprocessable_entity
    end
  end

  # Re-show the welcome banner to everyone (e.g. after editing the message). The
  # bulk clear runs off the request path (could span a large channel); the manage?
  # gate is already enforced by Admin::BaseController.
  def reset_welcome
    ResetChannelWelcomeJob.perform_later(@channel.id)
    redirect_to channel_admin_settings_path(@channel), notice: "Welcome message will be shown to all members again."
  end

  private

  # :name is intentionally NOT permitted here — renaming is a danger-zone operation.
  def settings_params
    params.require(:channel).permit(:description, :visibility, :avatar, :welcome_message, :allow_bots)
  end
end
