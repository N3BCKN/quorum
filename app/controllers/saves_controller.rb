# Toggling a PRIVATE bookmark on a Message. Message-polymorphic; gated by
# MessagePolicy#save? (you may save anything you can READ). Unlike pins this is
# per-account state that NO other user sees, so there is NO broadcast — the toggling
# client updates its own UI optimistically (message_actions_controller + saved_store)
# and the global "Saved" view reads the rows on its next load. The response carries
# no markup.
class SavesController < ApplicationController
  before_action :set_message

  # Per account + message throttle, same rationale as reactions/pins (bounds write
  # churn from a scripted client). Keyed by account, not IP.
  rate_limit to: 30, within: 1.minute,
             by: -> { "#{current_account&.id}:save:#{params[:message_id]}" },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

  def create
    authorize! @message, to: :save?
    # Idempotent: the unique (account_id, message_id) index makes a double-save a
    # no-op (concurrent duplicate raises RecordNotUnique → already saved).
    current_account.saved_messages.find_or_create_by!(message: @message)
    head :no_content
  rescue ActiveRecord::RecordNotUnique
    head :no_content
  end

  def destroy
    authorize! @message, to: :save?
    current_account.saved_messages.where(message: @message).destroy_all
    head :no_content
  end

  private

  def set_message
    @message = Message.find(params[:message_id])
  end
end
