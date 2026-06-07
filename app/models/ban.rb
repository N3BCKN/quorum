# Audit record for a channel ban. The LIVE flag is Membership#status = banned;
# a Ban is an append-only trace (who, when, why). Unbanning leaves Ban rows intact.
class Ban < ApplicationRecord
  belongs_to :channel
  belongs_to :account
  belongs_to :banned_by, class_name: "Account", optional: true

  validates :reason, length: { maximum: 500 }
end
