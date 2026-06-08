# A single DM message as a chat bubble. Renders the viewer-agnostic INCOMING
# variant; dm_message_controller flips it to the outgoing (own) variant at runtime
# per viewer, so the identical component works for both the initial page render
# and the DM-2 broadcast. Distinct from the room MessageComponent (which must not
# be edited) by design — DMs use a bubble layout, not avatar-row.
class DmMessageComponent < ApplicationComponent
  # `reactor_names` maps account_id -> global account_name for the reaction tooltip
  # (DMs have no per-channel identity); resolved once by the caller to avoid N+1.
  def initialize(message:, author_name:, reactor_names: {})
    @message = message
    @author_name = author_name
    @reactor_names = reactor_names
  end

  def timestamp
    @message.created_at.strftime("%l:%M %p").strip
  end
end
