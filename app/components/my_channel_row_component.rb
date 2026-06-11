# One row in the "My channels" popup: channel avatar + name + unread badge + star
# toggle + leave control. Carries the list-filter hooks (filter by channel name)
# and a stable id (dom_id) so a leave can remove just this row via Turbo.
#
# Unread badge id is namespaced `popup_unread_channel_<id>` — NOT the rail's
# `unread_channel_<id>` — so the two never collide while both are in the DOM and
# the live unread broadcasts (which target the rail's ids) don't touch popup rows.
class MyChannelRowComponent < ApplicationComponent
  def initialize(membership:, unread: NavUnread::ZERO)
    @membership = membership
    @channel = membership.channel
    @unread = unread
  end

  def row_id = dom_id(@membership)

  def badge_id = "popup_unread_channel_#{@channel.id}"

  # The owner cannot leave their own channel (MembershipPolicy#destroy?).
  def owner? = @channel.owner_id == @membership.account_id
end
