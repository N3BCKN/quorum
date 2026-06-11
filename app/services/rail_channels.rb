# The bounded set of channels the rail actually renders — NOT every channel the
# account can see. Favorites first (most-recently-favorited), then a few of the
# most-recently-joined non-favorites, plus the currently-open channel if it would
# otherwise fall outside the window. This is the fix for the rail running off
# screen: the rail now lists only the account's OWN memberships, capped.
#
# An account's active memberships are themselves capped at 100 (EnforcesChannelLimit),
# so loading them all and slicing in Ruby is bounded and cheap — no scan of the
# (potentially huge) public-channel set, and no per-row queries.
#
# Returns an Array<Channel> in display order. Each channel carries a virtual
# `rail_favorited` flag (Channel#rail_favorited) so the view needs no extra query.
module RailChannels
  RECENT_LIMIT = 8

  module_function

  # account: the viewer. current: the Channel currently open (or nil) — always
  # included so the active workspace is never missing from the rail.
  def for(account, current: nil)
    memberships = account.memberships.status_active
                         .includes(channel: { avatar_attachment: :blob })
                         .to_a

    favorites = memberships.select(&:favorited?)
                           .sort_by { |m| [ -m.favorited_at.to_f, m.channel.name.downcase ] }
    recents   = (memberships - favorites)
                .sort_by { |m| -(m.joined_at || m.created_at).to_f }
                .first(RECENT_LIMIT)

    chosen = favorites + recents
    if current && chosen.none? { |m| m.channel_id == current.id }
      extra = memberships.find { |m| m.channel_id == current.id }
      chosen << extra if extra
    end

    chosen.map do |membership|
      channel = membership.channel
      channel.rail_favorited = membership.favorited?
      channel
    end
  end
end
