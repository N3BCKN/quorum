class Room < ApplicationRecord
  belongs_to :channel
  has_many :messages, as: :messageable, dependent: :destroy

  # Same integer mapping as Membership#role so min_role compares directly by
  # level. nil = open to every active member (no rank gate).
  enum :min_role, { member: 0, moderator: 1, admin: 2 }, prefix: true

  before_validation :generate_slug, on: :create
  before_create :assign_position, unless: -> { position.present? && position.positive? }

  validates :name, presence: true
  validates :slug, presence: true,
                   format: { with: /\A[a-z0-9-]+\z/ },
                   uniqueness: { scope: :channel_id }

  # Rooms a member of the given role level may enter (nil min_role = open).
  scope :accessible_by_level, ->(level) {
    where("rooms.min_role IS NULL OR rooms.min_role <= ?", level)
  }

  private

  def generate_slug
    return if name.blank?

    base = name.parameterize
    base = "room" if base.blank?

    candidate = base
    suffix = 0
    while channel.rooms.where.not(id: id).exists?(slug: candidate)
      suffix += 1
      candidate = "#{base}-#{suffix}"
    end
    self.slug = candidate
  end

  def assign_position
    self.position = (channel.rooms.maximum(:position) || -1) + 1
  end
end
