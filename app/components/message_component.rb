# One message row. `display_name` is the author's per-channel Membership name
# (NOT Account#account_name) — resolved by the caller and passed in so the row
# stays a pure render and we avoid an N+1 per message.
class MessageComponent < ApplicationComponent
  # `reactor_names` maps account_id -> per-channel display_name for the reaction
  # tooltip; resolved once by the caller (page service / broadcast job) to avoid an
  # N+1 across the row set.
  # `mentioned_handles` is the set of account_names this message mentions (from the
  # durable Mention rows), resolved once by the caller so the body can highlight
  # them without an N+1 across the row set.
  def initialize(message:, display_name:, reactor_names: {}, mentioned_handles: [])
    @message = message
    @display_name = display_name
    @reactor_names = reactor_names
    @mentioned_handles = mentioned_handles
  end

  def timestamp
    @message.created_at.strftime("%l:%M %p").strip
  end
end
