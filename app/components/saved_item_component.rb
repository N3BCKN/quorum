# One row in the global "Saved messages" view: a COMPACT card (not the full message
# row — deliberately no hover toolbar, which would expose Pin/Edit/Delete out of
# context). Shows the message's context breadcrumb (also the jump link to the
# original), the author + body, and an inline Unsave control. Pure render — the
# caller (SavedMessagesList) resolves display_name / context_label / mentions so
# there's no DB work or N+1 here. Does NOT touch MessageComponent.
class SavedItemComponent < ApplicationComponent
  def initialize(message:, display_name:, context_label:, mentioned_accounts: {})
    @message = message
    @display_name = display_name
    @context_label = context_label
    @mentioned_accounts = mentioned_accounts
  end

  def timestamp
    @message.created_at.strftime("%b %-d, %Y · %l:%M %p").squeeze(" ")
  end

  # Deep link to the original message — same mechanism as a search result: the
  # room/conversation with `message_id`, so the timeline loads the window ending at
  # it and scrolls to + flashes the row (RoomMessagePage/ConversationMessagePage
  # `around_id`). Built from the preloaded messageable (no query).
  def jump_path
    target = @message.messageable
    case target
    when Room
      helpers.channel_room_path(target.channel_id, target, message_id: @message.id)
    when Conversation
      helpers.conversation_path(target, message_id: @message.id)
    end
  end

  # The existing private-bookmark toggle endpoint; inline Unsave hits DELETE here.
  def unsave_path
    helpers.message_save_path(@message)
  end

  def body_html
    highlight_mentions(@message.body, @mentioned_accounts, scope: @message.mention_scope)
  end

  def dom_id
    "saved_item_#{@message.id}"
  end
end
