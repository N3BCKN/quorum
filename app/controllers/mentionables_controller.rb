# @-autocomplete suggestions for a room's composer. Returns an HTML fragment (the
# suggestion rows rendered by MentionSuggestionComponent) that mention_controller
# splices into the tooltip — markup stays server-side (design-system rule).
#
# Authorization is the whole point: authorize! @room#show? gates the endpoint to
# members who can enter the room, and MentionableMembers only returns accounts
# inside that same boundary — so this never leaks accounts outside the caller's
# access.
class MentionablesController < ApplicationController
  before_action :set_room

  # The autocomplete fires per keystroke (client-debounced), each running an ILIKE
  # scan — cap it so a scripted client can't hammer the endpoint to load the DB or
  # bulk-harvest handles. Generous enough never to bite a human composing mentions;
  # keyed by account (not IP — users may share an egress IP). Mirrors ReactionsController.
  rate_limit to: 60, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

  def index
    authorize! @room, to: :show?

    # @everyone is offered only to those RoomPolicy lets fire it (mod/admin/owner) — a
    # UX hint; ResolveMentionScope re-checks on send regardless of what was suggested.
    suggestions = MentionableMembers.for(
      messageable: @room, query: params[:q], except: current_account,
      can_everyone: allowed_to?(:mention_everyone?, @room)
    )

    render MentionSuggestionComponent.with_collection(suggestions), layout: false
  end

  private

  def set_room
    @channel = Channel.find_by!(slug: params[:channel_id])
    @room = @channel.rooms.find_by!(slug: params[:room_id])
  end
end
