# The 72px graphite workspace rail: one tile per channel the account can see
# (Channel ≈ Slack workspace), an add-channel action, and a profile/settings foot.
class ChannelRailComponent < ApplicationComponent
  def initialize(channels:, current_channel:, current_account:)
    @channels = channels
    @current_channel = current_channel
    @current_account = current_account
  end

  def status_color
    case @current_account&.status
    when "online" then "bg-online"
    when "away"   then "bg-away"
    when "dnd"    then "bg-dnd"
    else "bg-text-dark-2/40"
    end
  end
end
