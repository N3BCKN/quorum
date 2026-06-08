# Durable per-(membership, room) read cursor. A Membership grants access to MANY
# rooms (Room.accessible_by_level), so the read position can't live on Membership
# — it needs one row per room. `last_read_message_id` is the highest Message id
# the account has read in this room; unread is derived from it (never COUNT(*) on
# the hot path — see the Unread service / scalability skill). DM read-state is the
# twin column conversation_participants.last_read_message_id.
class RoomRead < ApplicationRecord
  belongs_to :membership
  belongs_to :room

  validates :room_id, uniqueness: { scope: :membership_id }
end
