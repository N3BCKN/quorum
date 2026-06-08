# A direct-message container — 1:1 (direct) or group — outside any Channel.
# Messages attach polymorphically (Message#messageable), exactly like Room, so all
# engagement logic (attachments, soft-delete, cursor pagination) is reused as-is.
#
# 1:1 dedup: a direct Conversation carries a canonical `participants_key` (sorted
# account ids joined by "-"), backed by a unique index. The DB index — not the
# model validation — is the race-safe source of truth (see
# FindOrCreateDirectConversation).
class Conversation < ApplicationRecord
  enum :kind, { direct: 0, group: 1 }, default: :direct, prefix: true

  has_many :conversation_participants, dependent: :destroy
  has_many :accounts, through: :conversation_participants
  has_many :messages, as: :messageable, dependent: :destroy

  # Direct conversations carry the dedup key; groups never do. Uniqueness is
  # enforced by the DB unique index ALONE (not a model validation): a validation
  # would turn a genuine race into RecordInvalid, but FindOrCreateDirectConversation
  # relies on the index raising RecordNotUnique to re-fetch the winner.
  validates :participants_key, presence: true, if: :kind_direct?
  validates :participants_key, absence: true, unless: :kind_direct?

  # Canonical 1:1 key — order-independent so (a, b) and (b, a) collapse to one row.
  def self.participants_key_for(account_a, account_b)
    [ account_a.id, account_b.id ].sort.join("-")
  end

  def participant?(account)
    return false if account.nil?

    conversation_participants.exists?(account_id: account.id)
  end

  # The OTHER account in a 1:1 (operates on loaded participants to avoid an N+1
  # when the list eager-loads `conversation_participants: :account`).
  def other_account(than:)
    conversation_participants.to_a.find { |cp| cp.account_id != than.id }&.account
  end

  # Display title from the viewer's perspective: the other person's global handle
  # for a 1:1; a generic label for a group (named groups are a later slice).
  def title_for(account)
    if kind_direct?
      other = other_account(than: account)
      other&.account_name.presence || other&.email || "Direct message"
    else
      "Group conversation"
    end
  end
end
