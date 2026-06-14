# Loads a bounded, cursor-paginated page of a Conversation's messages. Direct
# mirror of RoomMessagePage (keyset on (created_at, id) — no OFFSET, never the
# full history). The only difference: DM author names come from the global
# Account#account_name (DMs have no per-channel Membership/display_name),
# resolved once to avoid an N+1 across the row set.
class ConversationMessagePage
  PAGE_SIZE = 50

  Result = Struct.new(:messages, :has_more, :before_time, :before_id, :anchor_dom_id, :has_newer,
                      :author_names, :reactor_names, :mentioned_accounts, :pinned_ids, :saved_ids,
                      keyword_init: true)

  # `around_id` (optional): load the window ENDING at that message (target is the
  # newest row, older context below) so a deep link lands ON it. Mirrors
  # RoomMessagePage — see its comments.
  # `viewer` (the current account) resolves this viewer's PRIVATE saved set for the
  # page in one query (no N+1). Optional (nil → no saved state).
  def initialize(conversation:, viewer: nil, before_time: nil, before_id: nil, around_id: nil)
    @conversation = conversation
    @viewer = viewer
    @before_time = before_time
    @before_id = before_id
    @around_id = around_id
  end

  def call
    # Soft-deleted messages stay as tombstones (no `kept` filter); keyset on
    # (created_at, id) is unaffected by deletions.
    target = @conversation.messages.find_by(id: @around_id) if @around_id.present?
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
      has_newer: (target ? @conversation.messages.after_cursor(target.created_at, target.id).exists? : false),
      author_names: author_names(messages),
      reactor_names: reactor_names(messages),
      mentioned_accounts: mentioned_accounts(messages),
      pinned_ids: pinned_ids(messages),
      saved_ids: saved_ids(messages)
    )
  end

  private

  # Newest-first window of PAGE_SIZE+1 rows: anchored (<= target), older-page (cursor),
  # or first paint. Preload reactions (with accounts) so counts/groups and the reactor
  # tooltip resolve in memory — DM reactor names are the global account_name, available
  # off the preloaded accounts (no extra query, no N+1).
  def page_rows(target)
    scope = @conversation.messages
                         .includes(author: { avatar_attachment: :blob }, reactions: :account,
                                   mentions: :account)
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

    Account.where(id: ids).pluck(:id, :account_name).to_h
  end

  # account_id -> global account_name for reactors (DMs have no per-channel
  # identity). Built from the preloaded reactions' accounts — zero extra queries.
  def reactor_names(messages)
    messages.flat_map(&:reactions)
            .map { |r| [ r.account_id, r.account.account_name ] }
            .to_h
  end

  # message_id -> { account_name.downcase => account_id } for highlighting + the
  # clickable hovercard, from the preloaded mentions (no N+1).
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
end
