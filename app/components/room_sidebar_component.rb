# The 280px sidebar for the open channel: header + the list of rooms the account
# may enter. Admins get the add-room action and drag-to-reorder.
class RoomSidebarComponent < ApplicationComponent
  def initialize(channel:, rooms:, current_room: nil, unread: nil)
    @channel = channel
    @rooms = rooms
    @current_room = current_room
    @unread = unread || NavUnread.empty
  end

  def room_unread(room) = @unread.room(room.id)

  def can_manage?
    helpers.allowed_to?(:create?, @channel.rooms.build)
  end

  # Channel-level admin gate (members/roles, invitations) — owner or channel
  # admin only. Distinct from #can_manage? (room creation via RoomPolicy).
  def can_manage_channel?
    helpers.allowed_to?(:manage?, @channel)
  end
end
