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
  # `pinned` is the SHARED pin state (viewer-agnostic) — drives the row indicator and
  # the Pin/Unpin toolbar label; resolved by the caller (page service / broadcast job).
  # `dom_id_prefix` namespaces the row id so the same message shown in the Pinned panel
  # / Saved view doesn't collide with its copy in the live timeline (nil = timeline).
  # `saved` is the viewer's PRIVATE bookmark state at render time — emitted as an
  # add-only seed for the client saved-store (never broadcast). Resolved by the caller.
  def initialize(message:, display_name:, reactor_names: {}, mentioned_accounts: {},
                 pinned: false, saved: false, dom_id_prefix: nil)
    @message = message
    @display_name = display_name
    @reactor_names = reactor_names
    @mentioned_accounts = mentioned_accounts
    @pinned = pinned
    @saved = saved
    @dom_id_prefix = dom_id_prefix
  end

  def timestamp
    @message.created_at.strftime("%l:%M %p").strip
  end

  # Row DOM id, optionally namespaced (see dom_id_prefix above). Broadcasts always
  # target the un-prefixed dom_id(@message), i.e. the timeline copy.
  def row_dom_id
    [ @dom_id_prefix, dom_id(@message) ].compact.join("_")
  end

  # PATCH/DELETE endpoint for this row's edit/delete actions. Derived from the
  # room (messageable) so the row stays a pure render with no extra params.
  def message_path
    room = @message.messageable
    helpers.channel_room_message_path(room.channel, room, @message)
  end

  # Thread panel for THIS message as a root (THREADS-1). Derived from the room, like
  # message_path, so the row stays a pure render.
  def thread_path
    room = @message.messageable
    helpers.channel_room_message_thread_path(room.channel, room, @message)
  end

  # The "N replies" indicator shows only on the live-timeline copy of a ROOT message
  # that has replies — never inside a panel (dom_id_prefix set) and never on a reply.
  # Deleted roots still show it (tombstone stays reachable) — placed outside the
  # tombstone block in the template.
  def show_thread_indicator?
    @dom_id_prefix.nil? && @message.parent_message_id.nil? && @message.replies_count.to_i.positive?
  end

  def last_reply_timestamp
    @message.last_reply_at&.strftime("%l:%M %p")&.strip
  end

  # Toggle endpoints for the shared pin / private save (message-polymorphic).
  def pin_path
    helpers.message_pin_path(@message)
  end

  def save_path
    helpers.message_save_path(@message)
  end
end
