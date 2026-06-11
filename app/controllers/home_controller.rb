class HomeController < ApplicationController
  skip_verify_authorized # shows the signed-in account's own data, no record to authorize

  WELCOME_CHANNELS = 5
  POPULAR_FALLBACK = 5

  def show
    # Quick access to a few of the account's channels, unread first. RailChannels
    # is already bounded (favorites + recent); NavUnread batches the badges.
    @channels = RailChannels.for(current_account)
    @unread = NavUnread.build(account: current_account, channels: @channels)
    # Stable unread-first sort: with_index preserves RailChannels' order within
    # each group (Ruby's sort_by is not guaranteed stable).
    @welcome_channels = @channels
                        .sort_by.with_index { |c, i| [ @unread.channel(c.id)[:count].positive? ? 0 : 1, i ] }
                        .first(WELCOME_CHANNELS)

    # No memberships yet — fall back to the public popular set so the screen is
    # still a useful starting point.
    if @welcome_channels.empty?
      @popular = Channel.visibility_public.active
                        .order(memberships_count: :desc, name: :asc).limit(POPULAR_FALLBACK)
    end
  end
end
