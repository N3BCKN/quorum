# The 72px graphite workspace rail: one tile per channel the account can see
# (Channel ≈ Slack workspace), an add-channel action, and a profile/settings foot.
class ChannelRailComponent < ApplicationComponent
  def initialize(channels:, current_channel:, current_account:, unread: nil)
    @channels = channels
    @current_channel = current_channel
    @current_account = current_account
    @unread = unread || NavUnread.empty
  end

  def channel_unread(channel) = @unread.channel(channel.id)

  def dms_unread = @unread.dms

  def status_color
    case @current_account&.status
    when "online" then "bg-online"
    when "away"   then "bg-away"
    when "dnd"    then "bg-dnd"
    else "bg-text-dark-2/40"
    end
  end

  # DMs are global (not channel-scoped): any signed-in account may list its own
  # conversations. Gate via the policy, never an inline rank check.
  def show_dms?
    helpers.allowed_to?(:index?, Conversation)
  end

  def dms_active?
    helpers.controller_name.in?(%w[conversations conversation_messages])
  end

  def saved_active?
    helpers.controller_name == "saved_messages"
  end
end
