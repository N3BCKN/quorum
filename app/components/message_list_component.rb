# The scrollable message timeline for a Room. Messages arrive ascending
# (oldest → newest). `author_names` maps account_id → per-channel display_name
# (resolved once by the controller; never per-row, to avoid N+1). Cursor data
# drives keyset loading of older history on scroll.
class MessageListComponent < ApplicationComponent
  # `reactor_names` maps account_id -> per-channel display_name for reaction
  # tooltips (resolved once by the page service; one map covers every row).
  # `current_account` seeds data-viewer-id on the container so
  # reaction_bar_controller can apply the per-viewer "mine" highlight.
  # `mentioned_accounts` maps message_id -> { account_name.downcase => account_id } for
  # highlighting + the clickable hovercard, resolved once by the page service (one map
  # covers every row, no N+1).
  def initialize(messages:, room:, author_names:, has_more:, before_time:, before_id:, current_account:,
                 reactor_names: {}, mentioned_accounts: {})
    @messages = messages
    @room = room
    @author_names = author_names
    @has_more = has_more
    @before_time = before_time
    @before_id = before_id
    @current_account = current_account
    @reactor_names = reactor_names
    @mentioned_accounts = mentioned_accounts
  end

  def display_name_for(message)
    @author_names[message.author_id] || message.author.account_name || "Unknown"
  end

  def mentioned_accounts_for(message)
    @mentioned_accounts[message.id] || {}
  end

  def container_id
    "#{dom_id(@room)}_messages"
  end

  def list_id
    "#{dom_id(@room)}_messages_list"
  end
end
