# The shared "Pinned" panel for a room, loaded into a turbo-frame from the room
# header. Read access is the same gate as entering the room (RoomPolicy#show?).
class RoomPinnedMessagesController < ApplicationController
  before_action :set_room

  def show
    authorize! @room, to: :show?
    @messageable = @room
    @panel = PinnedMessagesPanel.new(messageable: @room, viewer: current_account).call
    # Drives the per-row Unpin button reveal in the panel (cosmetic; MessagePolicy
    # still gates the DELETE). Rooms gate on RoomPolicy#moderate?.
    @viewer_can_moderate = allowed_to?(:moderate?, @room)
    # Turbo-frame fragment only — no shell layout.
    render "pinned_messages/show", layout: false
  end

  private

  def set_room
    channel = Channel.find_by!(slug: params[:channel_id])
    @room = channel.rooms.find_by!(slug: params[:room_id])
  end
end
