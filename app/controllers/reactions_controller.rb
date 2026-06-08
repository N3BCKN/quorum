# Toggling an emoji reaction on a Message. Message-polymorphic: the same endpoint
# serves room and DM messages — access is gated by MessagePolicy#react?, which
# delegates to the messageable's RoomPolicy#show? / ConversationPolicy#show?
# (never inline). Live UI for everyone (the reactor included, as a stream
# subscriber) comes from BroadcastReactionJob, so the response carries no markup.
class ReactionsController < ApplicationController
  before_action :set_message

  def create
    authorize! @message, to: :react?
    # No reactions on a tombstone — the deleted-message row renders no bar.
    return head :unprocessable_entity if @message.deleted?

    reaction = @message.reactions.find_or_initialize_by(account: current_account, emoji: params[:emoji])

    if reaction.persisted?
      reaction.destroy
      broadcast
    elsif reaction.save
      broadcast
    end
    # An emoji outside Reaction::EMOJI fails validation → no save, no broadcast.

    head :no_content
  end

  private

  def broadcast
    BroadcastReactionJob.perform_later(@message.id)
  end

  def set_message
    @message = Message.find(params[:message_id])
  end
end
