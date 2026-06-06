class MessagesController < ApplicationController
  layout "shell"

  before_action :set_channel
  before_action :set_room

  # Older-history page (keyset cursor); responds with a Turbo Stream that splices
  # the batch above the current top and refreshes the cursor sentinel.
  def index
    authorize! @room, to: :show?
    @page = RoomMessagePage.new(room: @room, before_time: params[:before_time], before_id: params[:before_id]).call

    respond_to(&:turbo_stream)
  end

  def create
    @message = @room.messages.new(message_params.merge(author: current_account))
    authorize! @message, to: :create?

    if @message.save
      # Variants off the request path — never inline (scalability/CLAUDE.md).
      ProcessMessageImagesJob.perform_later(@message.id) if @message.images.attached?
      @display_name = author_display_name
      respond_to(&:turbo_stream)
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @message = @room.messages.find(params[:id])
    authorize! @message
    @message.soft_delete!

    respond_to(&:turbo_stream)
  end

  private

  def set_channel
    @channel = Channel.find(params[:channel_id])
  end

  def set_room
    @room = @channel.rooms.find(params[:room_id])
  end

  # Author's per-channel name (Membership#display_name), with a defensive fallback.
  def author_display_name
    @channel.memberships.status_active.find_by(account_id: current_account.id)&.display_name ||
      current_account.account_name
  end

  def message_params
    params.require(:message).permit(:body, images: [])
  end
end
