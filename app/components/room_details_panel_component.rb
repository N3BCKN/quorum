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

  # Quick-pick roster, ordered online → away → dnd → offline (then by name). A
  # page-local sort of the few loaded members; the "See all" panel does the
  # authoritative full-roster sort. Uses the already-batched online_ids.
  def sorted_members
    @sorted_members ||= @members.sort_by do |m|
      [ Presence.rank(user_status: m.account.status, online: online_ids.include?(m.account_id)),
        m.display_name.downcase ]
    end
  end
end
