# Loads a bounded, cursor-paginated page of a Room's ATTACHMENTS for the "Files &
# resources" library. This is a READ-ONLY PROJECTION of existing message
# attachments — the same shape as RoomMessagePage / PinnedMessagesPanel (a filtered
# view of the messages table), here filtered to "the message carries an attachment
# of the active type". No new storage, no new model.
#
# Keyset on (created_at, id) — no OFFSET, never the whole history (scalability). The
# query eager-loads ONLY the attachment families it will render, so a fat room never
# triggers an N+1 across blobs/attachments (the main risk for this view). Author
# names are resolved once (per-channel Membership#display_name, never
# Account#account_name) to avoid an N+1 across the tile set.
class RoomFilesPage
  PAGE_SIZE = 40

  # Tab -> Active Storage attachment names it surfaces. "all" deliberately EXCLUDES
  # voice notes — audio lives under its own tab (a voice note in a general file grid
  # is unusual). Keys are the public `type` param values.
  FILTERS = {
    "all"       => %w[images documents],
    "images"    => %w[images],
    "documents" => %w[documents],
    "audio"     => %w[voice_note]
  }.freeze

  Result = Struct.new(:messages, :has_more, :before_time, :before_id, :filter, :families,
                      :author_names, keyword_init: true)

  def initialize(room:, filter: nil, before_time: nil, before_id: nil)
    @room = room
    @filter = FILTERS.key?(filter) ? filter : "all"
    @before_time = before_time
    @before_id = before_id
  end

  def call
    rows = page_rows
    has_more = rows.size > PAGE_SIZE
    messages = rows.first(PAGE_SIZE) # newest-first, no reverse — this view is newest-on-top
    oldest = messages.last           # ordered DESC, so the page's oldest row drives the next cursor

    Result.new(
      messages: messages,
      has_more: has_more,
      before_time: oldest&.created_at,
      before_id: oldest&.id,
      filter: @filter,
      families: families,
      author_names: author_names(messages)
    )
  end

  private

  def families = FILTERS.fetch(@filter)

  # Newest-first window of PAGE_SIZE+1 rows: this room's KEPT messages (soft-deleted
  # tombstones excluded — a deleted message's files must not surface) that own an
  # attachment of the active families. The IN-subquery is a semi-join hitting the
  # Active Storage composite index (record_type, record_id, name), keeping one row
  # per message so the keyset stays clean. `:author` is preloaded so the name
  # fallback (an ex-member missing from the display_name map) never N+1s.
  def page_rows
    scope = @room.messages.kept
                 .where(id: attachment_record_ids)
                 .includes(:author)
                 .order(created_at: :desc, id: :desc)
    scope = eager_load(scope)
    scope = scope.before_cursor(before_time_value, before_id_value) if cursor?
    scope.limit(PAGE_SIZE + 1).to_a
  end

  def attachment_record_ids
    ActiveStorage::Attachment.where(record_type: "Message", name: families).select(:record_id)
  end

  # Eager-load ONLY the families we render (blobs + variant records) — zero N+1 on
  # the tiles, and no wasted blob loads for families this tab hides.
  def eager_load(scope)
    scope = scope.with_attached_images     if families.include?("images")
    scope = scope.with_attached_documents  if families.include?("documents")
    scope = scope.with_attached_voice_note if families.include?("voice_note")
    scope
  end

  # A cursor counts only when BOTH parts resolve to usable values — a tampered or
  # malformed param (non-numeric id, unparseable time) falls back to the newest page
  # rather than raising (PG::InvalidTextRepresentation). before_id is coerced to the
  # keyset column's integer type; 0/negative means "no cursor".
  def cursor?
    before_time_value.present? && before_id_value.positive?
  end

  def before_id_value
    @before_id.to_i
  end

  def before_time_value
    return @before_time_value if defined?(@before_time_value)

    @before_time_value = @before_time.is_a?(String) ? Time.zone.parse(@before_time) : @before_time
  end

  # account_id -> per-channel display_name for every author on this page, in ONE
  # query (rooms show the per-channel name, which isn't on Account).
  def author_names(messages)
    ids = messages.map(&:author_id).uniq
    return {} if ids.empty?

    @room.channel.memberships.where(account_id: ids).pluck(:account_id, :display_name).to_h
  end
end
