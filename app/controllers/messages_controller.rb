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
      # Resolve the COLLECTIVE scope (@everyone / @here) first — authorization comes
      # from RoomPolicy via allowed_to? (never an inline rank check); a member's
      # @everyone is silently downgraded. The scope drives the @-badge fan-out below.
      ResolveMentionScope.call(@message, can_everyone: allowed_to?(:mention_everyone?, @room))
      # Persist individual @-mentions before fan-out/broadcast so both read the durable
      # rows: the broadcast highlights them and FanOutUnreadJob flags the mention badge.
      ResolveMentions.call(@message)
      # Variants off the request path — never inline (scalability/CLAUDE.md).
      ProcessMessageImagesJob.perform_later(@message.id) if @message.images.attached?
      # Live delivery: the message is appended for every subscriber (sender
      # included) via the broadcast, so the POST response only resets the composer.
      BroadcastRoomMessageJob.perform_later(@message.id)
      # Increment unread counters at recipients (never the author) + push badges.
      FanOutUnreadJob.perform_later(@message.id)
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

  def message_params
    params.require(:message).permit(:body, images: [])
  end
end
