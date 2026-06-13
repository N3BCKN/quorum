# Loads one thread for the "Thread" panel: a ROOT message + its flat, chronological
# replies (THREADS-1). Mirrors PinnedMessagesPanel — resolve author/reactor display
# names, mention maps and the viewer's saved set across ROOT + REPLIES together in ONE
# query each (no N+1 across the panel). Rooms only this phase.
#
# Name resolution uses the per-channel Membership#display_name (never Account#account_name),
# matching RoomMessagePage. Replies load on the (parent_message_id, created_at, id) index.
class ThreadPanel
  Result = Struct.new(:root, :replies, :author_names, :reactor_names, :mentioned_accounts, :saved_ids,
                      keyword_init: true)

  def initialize(root:, viewer:)
    @root = root
    @viewer = viewer
  end

  def call
    # Same preloads as RoomMessagePage so each row is a pure render (reaction bar counts
    # in memory; mentions/author/attachments preloaded — no N+1).
    replies = @root.replies
                   .includes(:reactions, author: { avatar_attachment: :blob }, mentions: :account)
                   .with_attached_images.with_attached_voice_note
                   .order(created_at: :asc, id: :asc)
                   .to_a

    rows = [ @root ] + replies

    Result.new(
      root: @root,
      replies: replies,
      author_names: author_names(rows),
      reactor_names: reactor_names(rows),
      mentioned_accounts: mentioned_accounts(rows),
      saved_ids: saved_ids(rows)
    )
  end

  private

  # account_id -> per-channel display_name for every author across root + replies.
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
