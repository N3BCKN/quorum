# Reorders a channel's rooms to match the given ordered list of room ids.
# Multi-row write, so it lives in a service (per CLAUDE.md), runs in one
# transaction, and is scoped to the channel — ids outside the channel are
# ignored, so it can never reposition another channel's rooms.
class ReorderRooms
  def initialize(channel:, ordered_ids:)
    @channel = channel
    @ordered_ids = Array(ordered_ids).map(&:to_i)
  end

  def call
    valid_ids = @channel.rooms.where(id: @ordered_ids).pluck(:id)
    ordered = @ordered_ids & valid_ids # keep request order, drop foreign ids

    Room.transaction do
      ordered.each_with_index do |id, index|
        @channel.rooms.where(id: id).update_all(position: index)
      end
    end
    true
  end
end
