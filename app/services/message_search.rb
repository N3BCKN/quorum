# Full-text search over messages the account is allowed to read. Postgres FTS
# (tsvector @@ websearch_to_tsquery), keyset-paginated by recency — mirrors
# RoomMessagePage's (created_at, id) DESC cursor, never OFFSET, never the full set.
#
# ACCESS: the result set is gated by Message.searchable_by(account) — the single
# source of truth for "can this account read this message" (active membership +
# room min_role gate; DM participant). Soft-deleted rows are excluded (.kept), and
# the partial GIN index only covers non-deleted rows. Search never surfaces a
# message — or its existence — outside that boundary.
#
# Highlighting: ts_headline wraps matches in control-char sentinels (NOT HTML —
# ts_headline does not escape body, so emitting its output as HTML would be XSS).
# SearchResultComponent escapes the snippet, THEN swaps the sentinels for <mark>.
class MessageSearch
  PAGE_SIZE = 50

  # Rare control chars that cannot occur in normal message text, so the component
  # can safely split on them after HTML-escaping the body.
  START_SEL = "".freeze
  STOP_SEL  = "".freeze
  HEADLINE_OPTS = "StartSel=#{START_SEL},StopSel=#{STOP_SEL},MaxFragments=2," \
                  "MaxWords=18,MinWords=5,FragmentDelimiter= … ".freeze

  # Per-hit context: the human label (e.g. "#engineering › general", or the DM
  # title) and the target record used to build the deep link to the message.
  Context = Struct.new(:label, :target, keyword_init: true)

  Result = Struct.new(:messages, :has_more, :before_time, :before_id,
                      :author_names, :contexts, :query, keyword_init: true)

  # `scope` optionally narrows results to a single Room or Conversation (the
  # "this room/conversation" search). It is applied ON TOP of searchable_by, so it
  # can only ever shrink the result set — never widen it past the access boundary.
  def initialize(account:, query:, scope: nil, before_time: nil, before_id: nil)
    @account = account
    @query = query.to_s.strip
    @scope = scope
    @before_time = before_time
    @before_id = before_id
  end

  def call
    return empty_result if @query.blank?

    rows = base_scope.limit(PAGE_SIZE + 1).to_a
    has_more = rows.size > PAGE_SIZE
    messages = rows.first(PAGE_SIZE)
    oldest = messages.last # newest-first, so the cursor anchor is the last row

    rooms = rooms_by_id(messages)
    conversations = conversations_by_id(messages)

    Result.new(
      messages: messages,
      has_more: has_more,
      before_time: oldest&.created_at,
      before_id: oldest&.id,
      author_names: author_names(messages, rooms),
      contexts: contexts(messages, rooms, conversations),
      query: @query
    )
  end

  private

  def empty_result
    Result.new(messages: [], has_more: false, before_time: nil, before_id: nil,
               author_names: {}, contexts: {}, query: @query)
  end

  def cursor?
    @before_time.present? && @before_id.present?
  end

  def before_time_value
    @before_time.is_a?(String) ? Time.zone.parse(@before_time) : @before_time
  end

  # One query, one round-trip: access-scoped + FTS filter + the highlighted snippet
  # selected alongside the row (read off message.search_snippet). Newest-first.
  def base_scope
    scope = Message.kept
                   .searchable_by(@account)
                   .where("messages.body_tsv @@ websearch_to_tsquery('simple', :q)", q: @query)
                   .select("messages.*", headline_select)
                   .order(created_at: :desc, id: :desc)
    scope = scope_filter(scope)
    scope = scope.before_cursor(before_time_value, @before_id) if cursor?
    scope
  end

  # Optional "this room / this conversation" narrowing, layered AFTER searchable_by
  # — purely additive, never widens past the access boundary.
  def scope_filter(rel)
    case @scope
    when Room         then rel.where(messageable_type: "Room", messageable_id: @scope.id)
    when Conversation then rel.where(messageable_type: "Conversation", messageable_id: @scope.id)
    else rel
    end
  end

  def headline_select
    # Strip the sentinel control chars from the body BEFORE ts_headline runs, so the
    # ONLY START_SEL/STOP_SEL bytes in the output are the ones ts_headline inserts.
    # Otherwise a user could type literal U+0001/U+0002 into a message and forge a
    # <mark> in their own snippet (cosmetic, but keep the sentinels strictly out-of-band).
    Message.sanitize_sql_array([
      "ts_headline('simple', translate(messages.body, chr(1) || chr(2), ''), " \
      "websearch_to_tsquery('simple', ?), ?) AS search_snippet",
      @query, HEADLINE_OPTS
    ])
  end

  # --- batch context resolution (no N+1 across the row set) -------------------

  # room_id -> Room (with channel preloaded) for the Room hits on this page.
  def rooms_by_id(messages)
    ids = messageable_ids(messages, "Room")
    return {} if ids.empty?

    Room.where(id: ids).includes(:channel).index_by(&:id)
  end

  # conversation_id -> Conversation (with participants+accounts) for the DM hits.
  def conversations_by_id(messages)
    ids = messageable_ids(messages, "Conversation")
    return {} if ids.empty?

    Conversation.where(id: ids)
                .includes(conversation_participants: :account)
                .index_by(&:id)
  end

  def messageable_ids(messages, type)
    messages.select { |m| m.messageable_type == type }.map(&:messageable_id).uniq
  end

  # message_id -> author name. Room hits use the per-channel Membership#display_name
  # (resolved in ONE query, keyed [channel_id, account_id]); DM hits use the global
  # Account#account_name. Mirrors the RoomMessagePage / ConversationMessagePage split.
  def author_names(messages, rooms)
    display_names = room_display_names(messages, rooms)
    account_names = dm_account_names(messages)

    messages.each_with_object({}) do |message, map|
      map[message.id] =
        if message.messageable_type == "Room"
          room = rooms[message.messageable_id]
          room && display_names[[ room.channel_id, message.author_id ]]
        else
          account_names[message.author_id]
        end
    end
  end

  def room_display_names(messages, rooms)
    room_messages = messages.select { |m| m.messageable_type == "Room" }
    return {} if room_messages.empty?

    channel_ids = rooms.values.map(&:channel_id).uniq
    author_ids = room_messages.map(&:author_id).uniq
    Membership.where(channel_id: channel_ids, account_id: author_ids)
              .pluck(:channel_id, :account_id, :display_name)
              .each_with_object({}) { |(cid, aid, name), map| map[[ cid, aid ]] = name }
  end

  def dm_account_names(messages)
    ids = messages.select { |m| m.messageable_type == "Conversation" }.map(&:author_id).uniq
    return {} if ids.empty?

    Account.where(id: ids).pluck(:id, :account_name).to_h
  end

  # message_id -> Context(label, target) for the result row's breadcrumb + link.
  def contexts(messages, rooms, conversations)
    messages.each_with_object({}) do |message, map|
      if message.messageable_type == "Room"
        room = rooms[message.messageable_id]
        next unless room

        map[message.id] = Context.new(label: "##{room.channel.name} › #{room.name}", target: room)
      else
        conversation = conversations[message.messageable_id]
        next unless conversation

        map[message.id] = Context.new(label: conversation.title_for(@account), target: conversation)
      end
    end
  end
end
