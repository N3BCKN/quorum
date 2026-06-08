# Loads a bounded, cursor-paginated page of a Conversation's messages. Direct
# mirror of RoomMessagePage (keyset on (created_at, id) — no OFFSET, never the
# full history). The only difference: DM author names come from the global
# Account#account_name (DMs have no per-channel Membership/display_name),
# resolved once to avoid an N+1 across the row set.
class ConversationMessagePage
  PAGE_SIZE = 50

  Result = Struct.new(:messages, :has_more, :before_time, :before_id, :author_names, :reactor_names,
                      :mentioned_handles, keyword_init: true)

  def initialize(conversation:, before_time: nil, before_id: nil)
    @conversation = conversation
    @before_time = before_time
    @before_id = before_id
  end

  def call
    # Soft-deleted messages stay as tombstones (no `kept` filter); keyset on
    # (created_at, id) is unaffected by deletions.
    # Preload reactions (with their accounts) so counts/groups and the reactor
    # tooltip resolve in memory — DM reactor names are the global account_name,
    # available straight off the preloaded accounts (no extra query, no N+1).
    scope = @conversation.messages
                         .includes(author: { avatar_attachment: :blob }, reactions: :account,
                                   mentions: :account)
                         .with_attached_images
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
      author_names: author_names(messages),
      reactor_names: reactor_names(messages),
      mentioned_handles: mentioned_handles(messages)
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

  # account_id -> global account_name for reactors (DMs have no per-channel
  # identity). Built from the preloaded reactions' accounts — zero extra queries.
  def reactor_names(messages)
    messages.flat_map(&:reactions)
            .map { |r| [ r.account_id, r.account.account_name ] }
            .to_h
  end

  # message_id -> Set(account_name) for highlighting, from the preloaded mentions
  # (no N+1). Built straight off the preloaded accounts.
  def mentioned_handles(messages)
    messages.each_with_object({}) do |message, map|
      handles = message.mentions.filter_map { |mention| mention.account.account_name }
      map[message.id] = handles.to_set if handles.any?
    end
  end
end
