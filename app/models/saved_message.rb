# A PRIVATE bookmark: this account saved this message for itself. Only the owner
# ever sees their saves (distinct from PinnedMessage, which is shared + moderated).
# Unique per (account, message). The saved LIST must additionally be filtered
# through Message.searchable_by so a message in a channel the account later left or
# was banned from never resurfaces — saving does not grant lasting access.
class SavedMessage < ApplicationRecord
  belongs_to :account
  belongs_to :message

  # Newest-saved first, for the global "Saved" view (keyset index on
  # (account_id, created_at, id)).
  scope :for_account, ->(account) { where(account_id: account.id).order(created_at: :desc, id: :desc) }
end
