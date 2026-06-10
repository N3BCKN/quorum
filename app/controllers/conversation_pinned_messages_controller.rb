# The shared "Pinned" panel for a conversation, loaded into a turbo-frame from the
# DM header. Read access is participant-only (ConversationPolicy#show?).
class ConversationPinnedMessagesController < ApplicationController
  before_action :set_conversation

  def show
    authorize! @conversation, to: :show?
    @messageable = @conversation
    @panel = PinnedMessagesPanel.new(messageable: @conversation, viewer: current_account).call
    # DMs have no moderation roles; the per-row Pin/Unpin button is revealed to any
    # participant by the controller's DM branch, so no moderation flag is needed.
    @viewer_can_moderate = false
    # Turbo-frame fragment only — no shell layout.
    render "pinned_messages/show", layout: false
  end

  private

  def set_conversation
    @conversation = Conversation.find(params[:conversation_id])
  end
end
