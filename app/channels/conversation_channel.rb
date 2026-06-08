class ConversationChannel < ApplicationCable::Channel
  # Authorize the connection AND the specific stream: only a participant of the
  # conversation (ConversationPolicy#show?) may subscribe. Any other account is
  # rejected and receives nothing. Narrowest possible stream:
  # "conversation:#{conversation.id}".
  def subscribed
    conversation = Conversation.find_by(id: params[:conversation_id])
    return reject unless conversation && allowed_to?(:show?, conversation)

    stream_from "conversation:#{conversation.id}"
  end
end
