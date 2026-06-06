# One message row. `display_name` is the author's per-channel Membership name
# (NOT Account#account_name) — resolved by the caller and passed in so the row
# stays a pure render and we avoid an N+1 per message.
class MessageComponent < ApplicationComponent
  def initialize(message:, display_name:)
    @message = message
    @display_name = display_name
  end

  def timestamp
    @message.created_at.strftime("%l:%M %p").strip
  end
end
