# Loads a bounded, cursor-paginated page of a Room's messages (newest window on
# first paint; strictly-older pages on scroll). Keyset on (created_at, id) — no
# OFFSET, never the full history (scalability). Resolves author display names
# once (Membership#display_name for THIS channel, never Account#account_name) to
# avoid an N+1 across the row set.
class RoomMessagePage
  PAGE_SIZE = 50

  Result = Struct.new(:messages, :has_more, :before_time, :before_id, :anchor_dom_id, :has_newer,
                      :author_names, :reactor_names, :mentioned_accounts, :pinned_ids, :saved_ids,
                      :thread_new_ids,
                      keyword_init: true)

  # `around_id` (optional): load the window ENDING at that message (the target is
  # the newest row in the page, older context below it) so a deep link lands ON it.
  # Older history still loads on scroll-up; `has_newer` flags that newer messages
  # exist past the anchor (drives the "Jump to latest" affordance).
  # `viewer` (the current account) resolves this viewer's PRIVATE saved set for the
  # page — one query, no N+1. Optional (nil → no saved state), so callers that don't
  # render per-viewer rows can omit it.
  def initialize(room:, viewer: nil, before_time: nil, before_id: nil, around_id: nil)
    @room = room
    @viewer = viewer
    @before_time = before_time
    @before_id = before_id
    @around_id = around_id
  end

  def call
    # Soft-deleted messages stay in the timeline as tombstones (product decision),
    # so we DON'T filter with `kept` here — MessageComponent renders the tombstone
    # for any message with deleted_at set. Keyset on (created_at, id) is unaffected
    # by deletions, so pagination stays consistent.
    target = @room.messages.find_by(id: @around_id) if @around_id.present?
    rows = page_rows(target)
    has_more = rows.size > PAGE_SIZE
    messages = rows.first(PAGE_SIZE).reverse # ascending for display
    oldest = messages.first

    Result.new(
      messages: messages,
      has_more: has_more,
      before_time: oldest&.created_at,
      before_id: oldest&.id,
      anchor_dom_id: (target && "message_#{target.id}"),
      has_newer: (target ? @room.messages.where(parent_message_id: nil).after_cursor(target.created_at, target.id).exists? : false),
      author_names: author_names(messages),
      reactor_names: reactor_names(messages),
      mentioned_accounts: mentioned_accounts(messages),
      pinned_ids: pinned_ids(messages),
      saved_ids: saved_ids(messages),
      thread_new_ids: thread_new_ids(messages)
    )
  end

  private

  # Newest-first window of PAGE_SIZE+1 rows. Three modes: anchored (<= target, so the
  # target is the newest in the page), older-page (keyset cursor), or first paint.
  # Preload :reactions so the reaction bar counts/groups in memory (no COUNT(*) per
  # message). Reactor display names are resolved separately in one query — rooms show
  # the per-channel name, which isn't on Account.
  def page_rows(target)
    # Root messages only — thread replies (parent_message_id set) never appear in the
    # main timeline (THREADS-1). Served by the partial index
    # index_messages_on_root_messageable_cursor. Applied to the shared scope so the
    # target / cursor / first-paint branches below all inherit it.
    scope = @room.messages.where(parent_message_id: nil)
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

  def author_names(messages)
    ids = messages.map(&:author_id).uniq
    return {} if ids.empty?

    @room.channel.memberships.where(account_id: ids).pluck(:account_id, :display_name).to_h
  end

  # account_id -> per-channel display_name for everyone who reacted on this page,
  # resolved in ONE query over the preloaded reactions (no N+1, no per-message
  # COUNT). Used for the "who reacted" tooltip.
  def reactor_names(messages)
    ids = messages.flat_map { |m| m.reactions.map(&:account_id) }.uniq
    return {} if ids.empty?

    @room.channel.memberships.where(account_id: ids).pluck(:account_id, :display_name).to_h
  end

  # message_id -> { account_name.downcase => account_id } for highlighting + the
  # clickable hovercard, from the preloaded mentions (no N+1). The mention targets the
  # GLOBAL account_name even though the row shows the per-channel display_name elsewhere.
  def mentioned_accounts(messages)
    messages.each_with_object({}) do |message, map|
      account_map = message.mentioned_account_map
      map[message.id] = account_map if account_map.any?
    end
  end

  # message ids that carry a SHARED pin (one query over the page; Set for O(1) reads).
  def pinned_ids(messages)
    ids = messages.map(&:id)
    return Set.new if ids.empty?

    PinnedMessage.where(message_id: ids).pluck(:message_id).to_set
  end

  # message ids the VIEWER privately saved (one query over the page).
  def saved_ids(messages)
    return Set.new if @viewer.nil?

    ids = messages.map(&:id)
    return Set.new if ids.empty?

    SavedMessage.where(account_id: @viewer.id, message_id: ids).pluck(:message_id).to_set
  end

  # THREADS-3 — root ids with UNSEEN thread replies for this viewer (drives the per-viewer
  # "new replies" dot). One query: the viewer's ThreadRead markers for the roots on this
  # page that actually have replies. A root is "new" when its denormalized last_reply_at is
  # newer than the viewer's marker — or, with no marker yet, when the viewer is the root
  # author (their own thread they haven't peeked at). Someone who is neither author nor a
  # prior visitor sees no dot (no noise). last_reply_at is denormalized, so no extra query.
  def thread_new_ids(messages)
    return Set.new if @viewer.nil?

    roots = messages.select { |m| m.replies_count.to_i.positive? && m.last_reply_at.present? }
    return Set.new if roots.empty?

    markers = ThreadRead.where(account_id: @viewer.id, root_message_id: roots.map(&:id))
                        .pluck(:root_message_id, :last_read_at).to_h
    roots.each_with_object(Set.new) do |root, set|
      read_at = markers[root.id]
      seen = read_at ? root.last_reply_at > read_at : root.author_id == @viewer.id
      set << root.id if seen
    end
  end
end
