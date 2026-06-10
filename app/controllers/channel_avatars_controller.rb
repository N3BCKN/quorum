class ChannelAvatarsController < ApplicationController
  before_action :set_channel

  # Active Storage's own blob/representation URLs are bearer-access — anyone holding
  # the URL can fetch the file. Gate avatar access behind ChannelPolicy#avatar?
  # (anyone who can see the channel), then redirect to the short-lived storage URL.
  # Same pattern as AccountAvatarsController / MessageImagesController.
  def show
    authorize! @channel, to: :avatar?
    raise ActiveRecord::RecordNotFound unless @channel.avatar.attached?

    # `attached?` only checks the DB attachment row; the blob FILE can still be
    # missing (storage cleared — gitignored in dev). 404 cleanly so the <img>
    # fallback can swap in initials rather than 500 inside Active Storage.
    blob = @channel.avatar.blob
    raise ActiveRecord::RecordNotFound unless blob.service.exist?(blob.key)

    target = params[:variant] == "thumb" ? @channel.avatar.variant(:thumb) : @channel.avatar
    redirect_to url_for(target), allow_other_host: true
  end

  # Remove the channel avatar photo. Management action — owner or channel admin.
  def destroy
    authorize! @channel, to: :manage?
    @channel.avatar.purge_later
    redirect_to channel_admin_settings_path(@channel), notice: "Channel photo removed."
  end

  private

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end
end
