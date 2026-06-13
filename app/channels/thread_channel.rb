class ThreadChannel < ApplicationCable::Channel
  # Authorize the connection AND the specific stream: a thread is reachable only by
  # someone who can see the room it lives in (RoomPolicy#show? — active, unbanned,
  # rank clears the room's min_role). Same policy as RoomChannel, so whoever cannot
  # listen to the room cannot listen to its threads. Narrowest possible stream:
  # "thread:#{root.id}". The root must belong to this room AND be a real root
  # (parent_message_id IS NULL) — replies are not subscribable, only their root.
  def subscribed
    room = Room.find_by(id: params[:room_id])
    root = room&.messages&.find_by(id: params[:message_id], parent_message_id: nil)
    return reject unless root && allowed_to?(:show?, room)

    stream_from "thread:#{root.id}"
  end
end
