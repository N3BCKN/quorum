class Membership < ApplicationRecord
  belongs_to :account
  belongs_to :channel, counter_cache: true

  enum :role, { member: 0, moderator: 1, admin: 2 }, default: :member
  enum :status, { active: 0, banned: 1 }, default: :active, prefix: true

  # display_name is the per-channel identity (NOT Account#account_name).
  validates :display_name, presence: true
  validates :account_id, uniqueness: { scope: :channel_id, message: "is already a member of this channel" }
end
