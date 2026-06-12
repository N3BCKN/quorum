class MessagesController < ApplicationController
  layout "shell"

  before_action :set_channel
  before_action :set_room

  # Anti-spam-flood: cap message creation per account (a generous typing burst,
  # well above human pace). `head :too_many_requests` mirrors reactions/pins/saves
  # — the composer simply isn't reset until the window clears.
  rate_limit to: 30, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  # Older-history page (keyset cursor); responds with a Turbo Stream that splices
  # the batch above the current top and refreshes the cursor sentinel.
  def index
    authorize! @room, to: :show?
    @page = RoomMessagePage.new(room: @room, viewer: current_account, before_time: params[:before_time], before_id: params[:before_id]).call

    respond_to(&:turbo_stream)
  end

  def create
    @message = @room.messages.new(message_params.merge(author: current_account))
    authorize! @message, to: :create?

    # The whole creation pipeline (save + mentions + broadcast + fan-out + notify)
    # lives in CreateRoomMessage, shared verbatim with the JSON API — so an API
    # message travels the exact same path as one typed into the composer.
    if CreateRoomMessage.call(message: @message, can_everyone: allowed_to?(:mention_everyone?, @room))
      respond_to(&:turbo_stream)
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
      end
    end
  end

  # Edit own message (author-only — MessagePolicy#update?). Body only; images are
  # left untouched. Recompute mentions on the new body so the re-rendered row
  # highlights correctly, but do NOT re-run FanOutUnreadJob — an edit must not mint
  # new unread/notifications. UI updates for everyone (author included) via the
  # broadcast replace, so the response itself carries no markup.
  def update
    @message = @room.messages.find(params[:id])
    authorize! @message, to: :update?

    if @message.update(edit_params.merge(edited_at: Time.current))
      @message.mentions.delete_all # drop stale individual mentions before re-resolving
      ResolveMentionScope.call(@message, can_everyone: allowed_to?(:mention_everyone?, @room))
      ResolveMentions.call(@message)
      BroadcastMessageUpdateJob.perform_later(@message.id)
      head :no_content
    else
      render plain: @message.errors.full_messages.to_sentence, status: :unprocessable_entity
    end
  end

  # Soft delete (author or channel moderator/admin/owner — MessagePolicy#destroy?).
  # The row stays in the DB (audit); the tombstone reaches every subscriber via the
  # broadcast replace, mirroring create.
  def destroy
    @message = @room.messages.find(params[:id])
    authorize! @message
    @message.soft_delete!
    BroadcastMessageUpdateJob.perform_later(@message.id)

    head :no_content
  end

  private

  def edit_params
    params.require(:message).permit(:body)
  end

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def set_room
    @room = @channel.rooms.find_by!(slug: params[:room_id])
  end

  def message_params
    params.require(:message).permit(:body, :voice_note, images: [], documents: [])
  end
end
