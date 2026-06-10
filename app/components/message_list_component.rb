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
  # `viewer_can_moderate` seeds data-viewer-can-moderate on the container so
  # message_actions_controller can reveal the Delete control on others' messages
  # for a channel moderator/admin/owner (RoomPolicy#moderate?, resolved once by the
  # caller). Cosmetic only — MessagePolicy still gates the DELETE server-side.
  # `anchor_dom_id` / `has_newer`: set when deep-linking to a message in history.
  # The container exposes the anchor to the messages Stimulus controller (scroll +
  # flash), and `has_newer` drives the "Jump to latest" pill back to the present.
  def initialize(messages:, room:, author_names:, has_more:, before_time:, before_id:, current_account:,
                 reactor_names: {}, mentioned_accounts: {}, viewer_can_moderate: false,
                 anchor_dom_id: nil, has_newer: false)
    @messages = messages
    @room = room
    @author_names = author_names
    @has_more = has_more
    @before_time = before_time
    @before_id = before_id
    @current_account = current_account
    @reactor_names = reactor_names
    @mentioned_accounts = mentioned_accounts
    @viewer_can_moderate = viewer_can_moderate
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
    "#{dom_id(@room)}_messages"
  end

  def list_id
    "#{dom_id(@room)}_messages_list"
  end
end
