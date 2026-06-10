# Toggling a SHARED pin on a Message. Message-polymorphic: the same endpoint serves
# room and DM messages — access is gated by MessagePolicy#pin?, which delegates to
# RoomPolicy#moderate? (rooms: moderator/admin/owner only) or ConversationPolicy#show?
# (DMs: any participant), never inline. Live UI for everyone (the pin indicator +
# Pin/Unpin toolbar state) comes from BroadcastPinJob, so the response carries no
# markup — exactly like ReactionsController.
class PinsController < ApplicationController
  before_action :set_message

  # Each accepted toggle enqueues a BroadcastPinJob that re-renders the row and fans
  # out to every stream subscriber. Throttle per account + message so a scripted
  # client can't rapid-toggle to amplify that fan-out (broadcast-amplification DoS).
  # Keyed by account (not IP — users may share an egress IP).
  rate_limit to: 30, within: 1.minute,
             by: -> { "#{current_account&.id}:pin:#{params[:message_id]}" },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

  def create
    authorize! @message, to: :pin?
    # No pinning a tombstone — MessagePolicy#pin? already rejects deleted, but guard
    # the race where it was deleted between the policy check and here.
    return head :unprocessable_entity if @message.deleted?

    # find_or_create_by + the unique index make a double-POST idempotent (a concurrent
    # duplicate raises RecordNotUnique → already pinned, nothing to do).
    PinnedMessage.find_or_create_by!(message: @message) { |pin| pin.pinned_by = current_account }
    broadcast
    head :no_content
  rescue ActiveRecord::RecordNotUnique
    head :no_content
  end

  def destroy
    authorize! @message, to: :pin?
    @message.pin&.destroy
    broadcast
    head :no_content
  end

  private

  def broadcast
    BroadcastPinJob.perform_later(@message.id)
  end

  def set_message
    @message = Message.find(params[:message_id])
  end
end
