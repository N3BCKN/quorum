# An `@account` reference inside a Message, resolved to a concrete Account at SEND
# time (not parse-on-render) so it can drive the unread mention badge today and
# notifications/querying later — see DOMAIN.md. ResolveMentions only ever creates
# rows for accounts that are authorized recipients of the message, so the mere
# existence of a Mention can't leak access. Because Message is polymorphic, this
# works identically for room messages and DMs with no branching here.
class Mention < ApplicationRecord
  belongs_to :message
  belongs_to :account

  # Mirrors the DB unique index on (message_id, account_id): one mention per
  # account per message. The index is the hard guard against races / insert_all
  # retries; this gives a clean validation error on the common path.
  validates :account_id, uniqueness: { scope: :message_id }
end
