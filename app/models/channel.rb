class Channel < ApplicationRecord
  belongs_to :owner, class_name: "Account"
  has_many :memberships, dependent: :destroy
  has_many :accounts, through: :memberships
  has_many :rooms, dependent: :destroy
<<<<<<< HEAD
  has_many :invitations, dependent: :destroy
=======
  has_many :bans, dependent: :destroy
>>>>>>> feat/admin-panel

  # prefix avoids clashing with the `public`/`private` keywords:
  # -> visibility_public?, visibility_private?, scope Channel.visibility_public
  enum :visibility, { public: 0, private: 1 }, prefix: true

  before_validation :generate_slug, on: :create

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9-]+\z/ }

  private

  def generate_slug
    return if name.blank?

    base = name.parameterize
    base = "channel" if base.blank?

    candidate = base
    suffix = 0
    while Channel.where.not(id: id).exists?(slug: candidate)
      suffix += 1
      candidate = "#{base}-#{suffix}"
    end
    self.slug = candidate
  end
end
