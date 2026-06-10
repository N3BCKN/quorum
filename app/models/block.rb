# A one-directional block: blocker_account no longer wants directed contact from
# blocked_account. The blocked side is NOT told. Effect is scoped to DIRECTED
# contact — DM (initiation + posting into an existing 1:1) and @-pings (mention
# notification/badge/email) — never to making the blocked account invisible in a
# room. Distinct from a channel-level Ban.
class Block < ApplicationRecord
  belongs_to :blocker_account, class_name: "Account"
  belongs_to :blocked_account, class_name: "Account"

  validates :blocked_account_id, uniqueness: { scope: :blocker_account_id }
  validate :not_self

  private

  def not_self
    return if blocker_account_id.nil? || blocked_account_id.nil?

    errors.add(:blocked_account_id, "can't block yourself") if blocker_account_id == blocked_account_id
  end
end
