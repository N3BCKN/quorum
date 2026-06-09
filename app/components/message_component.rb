# One message row. `display_name` is the author's per-channel Membership name
# (NOT Account#account_name) — resolved by the caller and passed in so the row
# stays a pure render and we avoid an N+1 per message.
class MessageComponent < ApplicationComponent
  # `reactor_names` maps account_id -> per-channel display_name for the reaction
  # tooltip; resolved once by the caller (page service / broadcast job) to avoid an
  # N+1 across the row set.
  # `mentioned_accounts` maps account_name.downcase -> account_id for this message's
  # individual mentions (from the durable Mention rows), resolved once by the caller so
  # the body can highlight them — and make each a clickable hovercard — without an N+1.
  def initialize(message:, display_name:, reactor_names: {}, mentioned_accounts: {})
    @message = message
    @display_name = display_name
    @reactor_names = reactor_names
    @mentioned_accounts = mentioned_accounts
  end

  def timestamp
    @message.created_at.strftime("%l:%M %p").strip
  end

  # PATCH/DELETE endpoint for this row's edit/delete actions. Derived from the
  # room (messageable) so the row stays a pure render with no extra params.
  def message_path
    room = @message.messageable
    helpers.channel_room_message_path(room.channel, room, @message)
  end
end
