# Loads the SHARED pinned messages for one Room or Conversation, for the "Pinned"
# panel. Pins are bounded per messageable (you can't pin the whole history), so this
# is a small set — but we still resolve author/reactor display names in ONE query
# (no N+1 across the panel), mirroring RoomMessagePage / ConversationMessagePage.
#
# Name resolution branches on the messageable, exactly like the broadcast jobs:
#   Room         → per-channel Membership#display_name (never account_name)
#   Conversation → global Account#account_name (DMs have no per-channel identity)
#
# `saved_ids` lets the panel seed each row's private "Saved" toolbar state for the
# viewer (consumed by saved_store on the client).
class PinnedMessagesPanel
  Result = Struct.new(:messages, :author_names, :reactor_names, :mentioned_accounts, :saved_ids,
                      keyword_init: true)

  def initialize(messageable:, viewer:)
    @messageable = messageable
    @viewer = viewer
  end

  def call
    # Most-recently-pinned first. Exclude tombstones: a soft-deleted message must not
    # surface as pinned content even if its pin row outlived it.
    messages = @messageable.messages
                           .joins(:pin).where(messages: { deleted_at: nil })
                           .includes(:reactions, author: { avatar_attachment: :blob }, mentions: :account)
                           .with_attached_images.with_attached_voice_note.with_attached_documents
                           .order("pinned_messages.created_at DESC")
                           .to_a

    Result.new(
      messages: messages,
      author_names: author_names(messages),
      reactor_names: reactor_names(messages),
      mentioned_accounts: mentioned_accounts(messages),
      saved_ids: saved_ids(messages)
    )
  end

  private

  def room? = @messageable.is_a?(Room)

  # account_id -> display name for authors (per-channel in rooms, global in DMs).
  def author_names(messages)
    ids = messages.map(&:author_id).uniq
    return {} if ids.empty?

    names_for(ids)
  end

  # account_id -> display name for reactors (the "who reacted" tooltip).
  def reactor_names(messages)
    ids = messages.flat_map { |m| m.reactions.map(&:account_id) }.uniq
    return {} if ids.empty?

    names_for(ids)
  end

  def names_for(account_ids)
    if room?
      @messageable.channel.memberships.where(account_id: account_ids).pluck(:account_id, :display_name).to_h
    else
      Account.where(id: account_ids).pluck(:id, :account_name).to_h
    end
  end

  # message_id -> { account_name.downcase => account_id } from preloaded mentions.
  def mentioned_accounts(messages)
    messages.each_with_object({}) do |message, map|
      account_map = message.mentioned_account_map
      map[message.id] = account_map if account_map.any?
    end
  end

  # Which of these messages the viewer has privately saved — one query (no N+1).
  def saved_ids(messages)
    ids = messages.map(&:id)
    return [] if ids.empty?

    SavedMessage.where(account_id: @viewer.id, message_id: ids).pluck(:message_id)
  end
end
