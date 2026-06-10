class Room < ApplicationRecord
  belongs_to :channel
  has_many :messages, as: :messageable, dependent: :destroy
  has_many :room_reads, dependent: :delete_all

  # Same integer mapping as Membership#role so min_role compares directly by
  # level. nil = open to every active member (no rank gate).
  enum :min_role, { member: 0, moderator: 1, admin: 2 }, prefix: true

  # Orthogonal to min_role: gates who can POST (not who can enter). Unlike
  # min_role these integers are NOT role levels — they're their own semantic.
  # everyone (default) = any room member; restricted = channel leadership only
  # (announcement room); locked = no one (closed). prefix: true → post_policy_*?.
  enum :post_policy, { everyone: 0, restricted: 1, locked: 2 }, default: :everyone, prefix: true

  before_validation :generate_slug, on: :create
  before_create :assign_position, unless: -> { position.present? && position.positive? }

  validates :name, presence: true
  validates :slug, presence: true,
                   format: { with: /\A[a-z0-9-]+\z/ },
                   uniqueness: { scope: :channel_id }

  # URLs address rooms by their stable per-channel slug, not the sequential id.
  # Generated once on create, so a rename never breaks existing links.
  def to_param = slug

  # Rooms a member of the given role level may enter (nil min_role = open).
  scope :accessible_by_level, ->(level) {
    where("rooms.min_role IS NULL OR rooms.min_role <= ?", level)
  }

  # Raising the rank gate must evict live subscribers who no longer clear it
  # (RoomChannel authorizes only at subscribe time).
  after_update_commit :evict_now_unauthorized_subscribers, if: :min_role_raised?

  private

  def min_role_raised?
    return false unless saved_change_to_min_role?

    before, after = saved_change_to_min_role
    before_level = before ? self.class.min_roles[before] : -1
    after_level  = after ? self.class.min_roles[after] : -1
    after_level > before_level
  end

  def evict_now_unauthorized_subscribers
    EvictRoomBelowMinRoleJob.perform_later(id)
  end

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
