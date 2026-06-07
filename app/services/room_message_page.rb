# Loads a bounded, cursor-paginated page of a Room's messages (newest window on
# first paint; strictly-older pages on scroll). Keyset on (created_at, id) — no
# OFFSET, never the full history (scalability). Resolves author display names
# once (Membership#display_name for THIS channel, never Account#account_name) to
# avoid an N+1 across the row set.
class RoomMessagePage
  PAGE_SIZE = 50

  Result = Struct.new(:messages, :has_more, :before_time, :before_id, :author_names, keyword_init: true)

  def initialize(room:, before_time: nil, before_id: nil)
    @room = room
    @before_time = before_time
    @before_id = before_id
  end

  def call
    # Soft-deleted messages stay in the timeline as tombstones (product decision),
    # so we DON'T filter with `kept` here — MessageComponent renders the tombstone
    # for any message with deleted_at set. Keyset on (created_at, id) is unaffected
    # by deletions, so pagination stays consistent.
    scope = @room.messages
                 .includes(:author).with_attached_images
                 .order(created_at: :desc, id: :desc)
    scope = scope.before_cursor(before_time_value, @before_id) if cursor?

    rows = scope.limit(PAGE_SIZE + 1).to_a
    has_more = rows.size > PAGE_SIZE
    messages = rows.first(PAGE_SIZE).reverse # ascending for display
    oldest = messages.first

    Result.new(
      messages: messages,
      has_more: has_more,
      before_time: oldest&.created_at,
      before_id: oldest&.id,
      author_names: author_names(messages)
    )
  end

  private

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
end
