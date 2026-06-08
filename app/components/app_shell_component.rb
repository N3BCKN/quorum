# The static app shell: graphite channel rail + room sidebar (off-canvas drawer on
# mobile) and a slot for the main column. The page renders its own <main> (and an
# optional details <aside>) into `content` as flex siblings of the nav group.
class AppShellComponent < ApplicationComponent
  def initialize(channels:, current_channel:, rooms:, current_account:, current_room: nil, unread: nil)
    @channels = channels
    @current_channel = current_channel
    @rooms = rooms
    @current_account = current_account
    @current_room = current_room
    @unread = unread || NavUnread.empty
  end
end
