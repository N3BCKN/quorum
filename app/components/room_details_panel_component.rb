# The right-hand details panel: channel summary, member count (counter cache,
# never COUNT(*)), and a few members. Off-canvas drawer on mobile.
class RoomDetailsPanelComponent < ApplicationComponent
  def initialize(channel:, members:, members_count:)
    @channel = channel
    @members = members
    @members_count = members_count
  end
end
