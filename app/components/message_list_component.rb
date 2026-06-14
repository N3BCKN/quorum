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
  # `pinned_ids` / `saved_ids` are Sets resolved once by the page service (one query
  # each, no N+1) — the shared pin state and the viewer's private saved set for the page.
  # `thread_new_ids` (THREADS-3) is a Set of root message ids that have unseen thread
  # replies for THIS viewer (resolved once by the page service, one query). Drives the
  # per-viewer "new replies" dot, rendered as a sibling of the row by TimelineRowComponent.
  def initialize(messages:, room:, author_names:, has_more:, before_time:, before_id:, current_account:,
                 reactor_names: {}, mentioned_accounts: {}, viewer_can_moderate: false,
                 pinned_ids: Set.new, saved_ids: Set.new, anchor_dom_id: nil, has_newer: false,
                 thread_new_ids: Set.new)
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
    @pinned_ids = pinned_ids
    @saved_ids = saved_ids
    @anchor_dom_id = anchor_dom_id
    @has_newer = has_newer
    @thread_new_ids = thread_new_ids
  end

  def thread_new?(message)
    @thread_new_ids.include?(message.id)
  end

  def pinned?(message)
    @pinned_ids.include?(message.id)
  end

  def saved?(message)
    @saved_ids.include?(message.id)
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
