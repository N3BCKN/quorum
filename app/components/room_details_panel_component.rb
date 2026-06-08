# The right-hand details panel: channel summary, member count (counter cache,
# never COUNT(*)), and a few members. Off-canvas drawer on mobile.
class RoomDetailsPanelComponent < ApplicationComponent
  # show_members gates the roster + count: only active members of the channel may
  # see who's in it. Non-members (and banned accounts) get the summary only.
  def initialize(channel:, members:, members_count:, rooms_count:, show_members: true)
    @channel = channel
    @members = members
    @members_count = members_count
    @rooms_count = rooms_count
    @show_members = show_members
  end

  # Batched technical presence for the roster — one pipelined Redis call, not one
  # per member. Only loaded when the roster is actually shown.
  def online_ids
    @online_ids ||= Presence.online_ids(@members.map(&:account_id))
  end
end
