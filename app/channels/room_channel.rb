class RoomChannel < ApplicationCable::Channel
  # Authorize the connection AND the specific stream: only an active (non-banned)
  # member whose rank clears the room's min_role gate (RoomPolicy#show?) may
  # subscribe. Narrowest possible stream: "room:#{room.id}".
  def subscribed
    room = Room.find_by(id: params[:room_id])
    return reject unless room && allowed_to?(:show?, room)

    stream_from "room:#{room.id}"
  end
end
