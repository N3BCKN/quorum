# A single DM message as a chat bubble. Renders the viewer-agnostic INCOMING
# variant; dm_message_controller flips it to the outgoing (own) variant at runtime
# per viewer, so the identical component works for both the initial page render
# and the DM-2 broadcast. Distinct from the room MessageComponent (which must not
# be edited) by design — DMs use a bubble layout, not avatar-row.
class DmMessageComponent < ApplicationComponent
  # `reactor_names` maps account_id -> global account_name for the reaction tooltip
  # (DMs have no per-channel identity); resolved once by the caller to avoid N+1.
  # `mentioned_accounts` maps account_name.downcase -> account_id for this message's
  # mentions (from the durable Mention rows), resolved once by the caller so the body
  # can highlight them — and make each a clickable hovercard — without an N+1. DMs have
  # no collective mentions, so no scope is passed to the highlighter.
  def initialize(message:, author_name:, reactor_names: {}, mentioned_accounts: {})
    @message = message
    @author_name = author_name
    @reactor_names = reactor_names
    @mentioned_accounts = mentioned_accounts
  end

  def timestamp
    @message.created_at.strftime("%l:%M %p").strip
  end

  # PATCH/DELETE endpoint for this row's edit/delete actions. Derived from the
  # conversation (messageable) so the row stays a pure render with no extra params.
  def message_path
    helpers.conversation_message_path(@message.messageable, @message)
  end
end
