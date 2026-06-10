# Loads the viewer's PRIVATE "Saved messages" — newest-saved first, spanning every
# room and DM. SECURITY boundary: the rows are re-filtered through
# Message.searchable_by(viewer) so a message in a channel the viewer later left or
# was banned from never resurfaces; saving granted no lasting access. Tombstones are
# dropped too.
#
# Names are resolved WITHOUT an N+1 across the heterogeneous set: DM authors use the
# global account_name; room authors use the per-channel Membership#display_name,
# resolved in ONE membership query batched across all channels on the page.
#
# Bounded to the newest PAGE_SIZE for this slice (a secondary view); `has_more`
# drives an honest "showing your most recent" note rather than a second keyset path.
class SavedMessagesList
  PAGE_SIZE = 50

  Result = Struct.new(:rows, :has_more, keyword_init: true)
  Row = Struct.new(:message, :display_name, :mentioned_accounts, keyword_init: true)

  def initialize(viewer:)
    @viewer = viewer
  end

  def call
    saves = base_scope.limit(PAGE_SIZE + 1).to_a
    has_more = saves.size > PAGE_SIZE
    saves = saves.first(PAGE_SIZE)
    messages = saves.map(&:message)
    names = resolve_names(messages)

    rows = saves.map do |save|
      Row.new(message: save.message,
              display_name: names[save.message.id],
              mentioned_accounts: save.message.mentioned_account_map)
    end

    Result.new(rows: rows, has_more: has_more)
  end

  private

  # for_account orders newest-first; the searchable_by merge + kept filter enforce
  # the read boundary. messageable is preloaded so per-row name resolution and the
  # component branch never hit the DB.
  def base_scope
    SavedMessage.for_account(@viewer)
                .joins(:message)
                .merge(Message.searchable_by(@viewer))
                .where(messages: { deleted_at: nil })
                .includes(message: [
                            :messageable, :reactions, :pin,
                            { author: { avatar_attachment: :blob } },
                            { mentions: :account },
                            { images_attachments: :blob }, { voice_note_attachment: :blob }
                          ])
  end

  # message_id -> author display name. DM = global account_name; Room = per-channel
  # display_name, looked up in ONE query across every channel on the page.
  def resolve_names(messages)
    names = {}
    room_messages, dm_messages = messages.partition { |m| m.messageable_type == "Room" }

    dm_messages.each { |m| names[m.id] = m.author.account_name }

    unless room_messages.empty?
      lookup = room_display_names(room_messages)
      room_messages.each do |m|
        names[m.id] = lookup[[ m.messageable.channel_id, m.author_id ]] || m.author.account_name
      end
    end

    names
  end

  def room_display_names(room_messages)
    channel_ids = room_messages.map { |m| m.messageable.channel_id }.uniq
    author_ids = room_messages.map(&:author_id).uniq

    Membership.where(channel_id: channel_ids, account_id: author_ids)
              .pluck(:channel_id, :account_id, :display_name)
              .each_with_object({}) { |(cid, aid, name), h| h[[ cid, aid ]] = name }
  end
end
