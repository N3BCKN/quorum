class Identity < ApplicationRecord
  belongs_to :account

  validates :provider, presence: true
  validates :uid, presence: true, uniqueness: { scope: :provider }
end
