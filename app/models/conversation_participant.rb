# Join row between an Account and a Conversation. Carries the per-conversation
# read cursor (`last_read_message_id`) used by a later unread-counts slice.
class ConversationParticipant < ApplicationRecord
  belongs_to :conversation
  belongs_to :account

  validates :account_id, uniqueness: { scope: :conversation_id }
end
