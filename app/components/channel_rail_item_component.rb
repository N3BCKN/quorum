# One channel tile in the rail. Active channel gets the accent bar + ring.
class ChannelRailItemComponent < ApplicationComponent
  def initialize(channel:, active:, unread: NavUnread::ZERO)
    @channel = channel
    @active = active
    @unread = unread
  end

  def tile_classes
    if @active
      "bg-accent text-white ring-2 ring-accent/30"
    else
      "bg-ink-3 text-text-dark-2 group-hover:text-text-dark group-hover:bg-ink-2 press"
    end
  end
end
