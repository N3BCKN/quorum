# Loads one page of a thread for the "Thread" panel: a ROOT message + a bounded,
# cursor-paginated window of its flat chronological replies (THREADS-1). A direct mirror
# of RoomMessagePage — keyset on (created_at, id), newest window on open, strictly-older
# pages on scroll-up, and a deep-link `around_id` to land on a specific reply — but scoped
# to @root.replies and served by index_messages_on_parent_and_cursor. Never loads the full
# reply history (scalability). Resolves author/reactor display names, mention maps, shared
# pins and the viewer's saved set across ROOT + the loaded replies in ONE query each (no N+1).
#
# Name resolution uses the per-channel Membership#display_name (never Account#account_name),
# matching RoomMessagePage. Rooms only this phase.
class ThreadPanel
  PAGE_SIZE = 50

  Result = Struct.new(:root, :replies, :has_more, :before_time, :before_id, :anchor_dom_id, :has_newer,
                      :author_names, :reactor_names, :mentioned_accounts, :pinned_ids, :saved_ids,
                      keyword_init: true)

  # `around_id` (optional): load the window ENDING at that reply (the deep-link target is the
  # newest row in the page, older context above it) so a search hit / email link lands ON it.
  # Older replies still load on scroll-up; `has_newer` flags that newer replies exist past the
  # anchor (drives the "Jump to latest" affordance back to the newest window). A stale/absent
  # id resolves to nil and falls back to the newest window.
  def initialize(root:, viewer:, before_time: nil, before_id: nil, around_id: nil)
    @root = root
    @viewer = viewer
    @before_time = before_time
    @before_id = before_id
    @around_id = around_id
  end

  def call
    target = @root.replies.find_by(id: @around_id) if @around_id.present?
    rows = page_rows(target)
    has_more = rows.size > PAGE_SIZE
    replies = rows.first(PAGE_SIZE).reverse # ascending for display
    oldest = replies.first

    # Root + the loaded replies — the set we resolve names/pins/saved across in one query each.
    panel_rows = [ @root ] + replies

    Result.new(
      root: @root,
      replies: replies,
      has_more: has_more,
      before_time: oldest&.created_at,
      before_id: oldest&.id,
      anchor_dom_id: (target && "thread_message_#{target.id}"),
      has_newer: (target ? @root.replies.after_cursor(target.created_at, target.id).exists? : false),
      author_names: author_names(panel_rows),
      reactor_names: reactor_names(panel_rows),
      mentioned_accounts: mentioned_accounts(panel_rows),
      pinned_ids: pinned_ids(panel_rows),
      saved_ids: saved_ids(panel_rows)
    )
  end

  private

  # Newest-first window of PAGE_SIZE+1 replies. Three modes: anchored (<= target, so the
  # target is the newest in the page), older-page (keyset cursor), or first paint. Same
  # preloads as RoomMessagePage so each row is a pure render (reaction bar counts in memory;
  # mentions/author/attachments preloaded — no N+1). Served by index_messages_on_parent_and_cursor.
  def page_rows(target)
    scope = @root.replies
                 .includes(:reactions, author: { avatar_attachment: :blob }, mentions: :account)
                 .with_attached_images.with_attached_voice_note.with_attached_documents
                 .order(created_at: :desc, id: :desc)
    scope =
      if target
        scope.where("(messages.created_at, messages.id) <= (?, ?)", target.created_at, target.id)
      elsif cursor?
        scope.before_cursor(before_time_value, @before_id)
      else
        scope
      end
    scope.limit(PAGE_SIZE + 1).to_a
  end

  def cursor?
    @before_time.present? && @before_id.present?
  end

  def before_time_value
    @before_time.is_a?(String) ? Time.zone.parse(@before_time) : @before_time
  end

  # account_id -> per-channel display_name for every author across root + the loaded replies.
  def author_names(rows)
    ids = rows.map(&:author_id).uniq
    return {} if ids.empty?

    names_for(ids)
  end

  # account_id -> per-channel display_name for everyone who reacted (the "who reacted"
  # tooltip), resolved in ONE query over the preloaded reactions.
  def reactor_names(rows)
    ids = rows.flat_map { |m| m.reactions.map(&:account_id) }.uniq
    return {} if ids.empty?

    names_for(ids)
  end

  def names_for(account_ids)
    channel.memberships.where(account_id: account_ids).pluck(:account_id, :display_name).to_h
  end

  # message_id -> { account_name.downcase => account_id } from the preloaded mentions.
  def mentioned_accounts(rows)
    rows.each_with_object({}) do |message, map|
      account_map = message.mentioned_account_map
      map[message.id] = account_map if account_map.any?
    end
  end

  # message ids (root + replies) that carry a SHARED pin — one query over the page; Set for
  # O(1) reads, so neither the root nor any reply calls pin.present? per row (no N+1).
  def pinned_ids(rows)
    ids = rows.map(&:id)
    return Set.new if ids.empty?

    PinnedMessage.where(message_id: ids).pluck(:message_id).to_set
  end

  # Which rows the viewer has privately saved — one query (no N+1).
  def saved_ids(rows)
    ids = rows.map(&:id)
    return Set.new if ids.empty?

    SavedMessage.where(account_id: @viewer.id, message_id: ids).pluck(:message_id).to_set
  end

  def channel
    @root.messageable.channel
  end
end
