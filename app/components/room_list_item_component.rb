# One room link in the sidebar. Shows a lock when the room is rank-restricted and
# carries reorder metadata when the current account may manage the channel.
class RoomListItemComponent < ApplicationComponent
  def initialize(room:, channel:, active:, draggable: false, unread: NavUnread::ZERO)
    @room = room
    @channel = channel
    @active = active
    @draggable = draggable
    @unread = unread
  end

  def link_classes
    base = "group flex items-center justify-between gap-2 px-2.5 h-8 rounded-lg text-[14px] t-fast"
    if @active
      "#{base} bg-accent/15 text-text-dark font-semibold"
    else
      "#{base} text-text-dark-2 hover:bg-ink-3 hover:text-text-dark press"
    end
  end
end
