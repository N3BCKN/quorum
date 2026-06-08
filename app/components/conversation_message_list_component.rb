# The scrollable DM timeline. Messages arrive ascending (oldest → newest).
# `author_names` maps account_id → Account#account_name (resolved once by the page
# service; never per-row, to avoid N+1). `current_account` seeds the viewer id on
# the container so dm_message_controller can align each bubble. Mirrors
# MessageListComponent but conversation-scoped: the container drives
# conversation_channel_controller for live delivery (DM-2).
class ConversationMessageListComponent < ApplicationComponent
  # `mentioned_handles` maps message_id -> Set(account_name) for highlighting,
  # resolved once by the page service (one map covers every row, no N+1).
  def initialize(conversation:, messages:, author_names:, has_more:, before_time:, before_id:, current_account:,
                 reactor_names: {}, mentioned_handles: {})
    @conversation = conversation
    @messages = messages
    @author_names = author_names
    @has_more = has_more
    @before_time = before_time
    @before_id = before_id
    @current_account = current_account
    @reactor_names = reactor_names
    @mentioned_handles = mentioned_handles
  end

  def display_name_for(message)
    @author_names[message.author_id] || message.author.account_name || "Unknown"
  end

  def mentioned_handles_for(message)
    @mentioned_handles[message.id] || []
  end

  def container_id
    "#{dom_id(@conversation)}_messages"
  end

  def list_id
    "#{dom_id(@conversation)}_messages_list"
  end

  def title
    @conversation.title_for(@current_account)
  end
end
