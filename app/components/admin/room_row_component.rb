# One row in the admin room-management list: drag handle (reorder), name, rank gate,
# and edit/delete links to the EXISTING room CRUD endpoints (slice 3). Reorder reuses
# the existing room_reorder_controller; the list container wires its url value.
class Admin::RoomRowComponent < ApplicationComponent
  def initialize(room:, channel:)
    @room = room
    @channel = channel
  end
end
