# Toggling an emoji reaction on a Message. Message-polymorphic: the same endpoint
# serves room and DM messages — access is gated by MessagePolicy#react?, which
# delegates to the messageable's RoomPolicy#engage? / ConversationPolicy#post?
# (never inline; the DM path also enforces blocks). Live UI for everyone (the
# reactor included, as a stream subscriber) comes from BroadcastReactionJob, so
# the response carries no markup.
class ReactionsController < ApplicationController
  before_action :set_message

  # Each accepted toggle enqueues a BroadcastReactionJob that re-renders the
  # message row and fans out to every stream subscriber. Throttle per account +
  # message so a scripted client can't rapid-toggle one emoji to amplify that
  # fan-out (broadcast-amplification DoS). Generous enough never to bite a human
  # clicking pills. Keyed by account (not IP — users may share an egress IP).
  rate_limit to: 30, within: 1.minute,
             by: -> { "#{current_account&.id}:#{params[:message_id]}" },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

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
