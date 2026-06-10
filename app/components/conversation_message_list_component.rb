# The scrollable DM timeline. Messages arrive ascending (oldest → newest).
# `author_names` maps account_id → Account#account_name (resolved once by the page
# service; never per-row, to avoid N+1). `current_account` seeds the viewer id on
# the container so dm_message_controller can align each bubble. Mirrors
# MessageListComponent but conversation-scoped: the container drives
# conversation_channel_controller for live delivery (DM-2).
class ConversationMessageListComponent < ApplicationComponent
  # `mentioned_accounts` maps message_id -> { account_name.downcase => account_id } for
  # highlighting + the clickable hovercard, resolved once by the page service (no N+1).
  # `anchor_dom_id` / `has_newer`: set when deep-linking to a message in history
  # (search result). The container exposes the anchor to the messages Stimulus
  # controller (scroll + flash); `has_newer` drives the "Jump to latest" pill.
  def initialize(conversation:, messages:, author_names:, has_more:, before_time:, before_id:, current_account:,
                 reactor_names: {}, mentioned_accounts: {}, anchor_dom_id: nil, has_newer: false)
    @conversation = conversation
    @messages = messages
    @author_names = author_names
    @has_more = has_more
    @before_time = before_time
    @before_id = before_id
    @current_account = current_account
    @reactor_names = reactor_names
    @mentioned_accounts = mentioned_accounts
    @anchor_dom_id = anchor_dom_id
    @has_newer = has_newer
  end

  def display_name_for(message)
    @author_names[message.author_id] || message.author.account_name || "Unknown"
  end

  def mentioned_accounts_for(message)
    @mentioned_accounts[message.id] || {}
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
