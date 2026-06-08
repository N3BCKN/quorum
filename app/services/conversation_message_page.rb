# Loads a bounded, cursor-paginated page of a Conversation's messages. Direct
# mirror of RoomMessagePage (keyset on (created_at, id) — no OFFSET, never the
# full history). The only difference: DM author names come from the global
# Account#account_name (DMs have no per-channel Membership/display_name),
# resolved once to avoid an N+1 across the row set.
class ConversationMessagePage
  PAGE_SIZE = 50

  Result = Struct.new(:messages, :has_more, :before_time, :before_id, :author_names, keyword_init: true)

  def initialize(conversation:, before_time: nil, before_id: nil)
    @conversation = conversation
    @before_time = before_time
    @before_id = before_id
  end

  def call
    # Soft-deleted messages stay as tombstones (no `kept` filter); keyset on
    # (created_at, id) is unaffected by deletions.
    scope = @conversation.messages
                         .includes(author: { avatar_attachment: :blob }).with_attached_images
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

    Account.where(id: ids).pluck(:id, :account_name).to_h
  end
end
