# When a room's min_role is raised, active members whose rank no longer clears
# the gate must lose their live subscription (RoomPolicy is only checked at
# subscribe time). Runs the membership query off the request path (scalability)
# and disconnects each now-unauthorized account so it re-subscribes and re-auths.
class EvictRoomBelowMinRoleJob < ApplicationJob
  queue_as :realtime

  def perform(room_id)
    room = Room.find_by(id: room_id)
    return unless room&.min_role # nil min_role = open to all; nothing to evict

    level = Room.min_roles[room.min_role]
    latest = Message.where(messageable_type: "Room", messageable_id: room.id).maximum(:id)
    room.channel.memberships.status_active
        .where("role < ?", level)
        .pluck(:account_id)
        .each do |account_id|
          DisconnectAccountConnectionsJob.perform_later(account_id)
          # Clear the now-inaccessible room's unread counter so its stale count
          # can't linger in the member's nav (incl. the channel-rail sum, which
          # reads per-room keys). They re-render it gone on reconnect, and
          # NavUnread also filters the room out — no live broadcast needed.
          Unread.reset(account_id, Unread.room_scope(room.id), latest || 0)
        end
  end
end
