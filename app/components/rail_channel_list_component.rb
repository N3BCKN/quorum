# The rail's independently-scrolling channel-tile region (#rail_channels). Renders
# the bounded RailChannels set: favorites first, a thin divider, then the recents.
# Extracted from ChannelRailComponent so the favorite-toggle / leave actions can
# re-render JUST this region via Turbo (the rest of the rail is untouched).
#
# `channels` is the ordered Array<Channel> from RailChannels.for (each carries the
# virtual #rail_favorited flag). `unread` is a NavUnread::Summary.
class RailChannelListComponent < ApplicationComponent
  def initialize(channels:, current_channel:, unread: nil)
    @channels = channels
    @current_channel = current_channel
    @unread = unread || NavUnread.empty
  end

  def favorites = @channels.select(&:rail_favorited)

  def recents = @channels.reject(&:rail_favorited)

  def channel_unread(channel) = @unread.channel(channel.id)

  def active?(channel) = channel == @current_channel
end
