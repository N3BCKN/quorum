class ConversationMessagesController < ApplicationController
  layout "shell"

  before_action :set_conversation

  # Older-history page (keyset cursor) — Turbo Stream splices the batch above the
  # current top and refreshes the cursor sentinel. Mirrors MessagesController#index.
  def index
    authorize! @conversation, to: :show?
    @page = ConversationMessagePage.new(
      conversation: @conversation,
      before_time: params[:before_time],
      before_id: params[:before_id]
    ).call

    respond_to(&:turbo_stream)
  end

  def create
    @message = @conversation.messages.new(message_params.merge(author: current_account))
    # MessagePolicy#create? delegates to ConversationPolicy#show? — participant-only.
    authorize! @message, to: :create?

    if @message.save
      # Persist @-mentions before fan-out/broadcast so both read the durable rows:
      # the broadcast highlights them and FanOutUnreadJob flags the mention badge.
      ResolveMentions.call(@message)
      # Variants off the request path — never inline (scalability/CLAUDE.md).
      ProcessMessageImagesJob.perform_later(@message.id) if @message.images.attached?
      # Live delivery (DM-2): the broadcast appends the bubble for every subscriber
      # (both participants, sender included), so the POST response only resets the
      # composer — mirrors MessagesController + BroadcastRoomMessageJob.
      BroadcastConversationMessageJob.perform_later(@message.id)
      # Increment unread counters at recipients (never the author) + push badges.
      FanOutUnreadJob.perform_later(@message.id)
      respond_to(&:turbo_stream)
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
      end
    end
  end

  private

  def set_conversation
    @conversation = Conversation.find(params[:conversation_id])
  end

  def message_params
    params.require(:message).permit(:body, images: [])
  end
end
