class Channel < ApplicationRecord
  # Avatar attachment rules — mirror Account/Message image policy (smaller cap; a
  # channel avatar never needs to be as large as a posted image).
  AVATAR_ALLOWED_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  AVATAR_MAX_BYTES = 5.megabytes

  # Virtual, non-persisted flag set by RailChannels.for so the rail can mark/order
  # favorites without an extra query or a singleton hack. Per-viewer, never stored.
  attr_accessor :rail_favorited

  belongs_to :owner, class_name: "Account"
  has_many :memberships, dependent: :destroy
  has_many :accounts, through: :memberships
  has_many :rooms, dependent: :destroy
  has_many :invitations, dependent: :destroy
  has_many :bans, dependent: :destroy

  # Thumb variant is preprocessed off the request path (ProcessChannelAvatarJob);
  # never generate it inline (CLAUDE.md/scalability).
  has_one_attached :avatar do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 160, 160 ]
  end

  # prefix avoids clashing with the `public`/`private` keywords:
  # -> visibility_public?, visibility_private?, scope Channel.visibility_public
  enum :visibility, { public: 0, private: 1 }, prefix: true

  # Archiving (soft, reversible). An archived channel is fully read-only and is
  # excluded from active lists (ChannelPolicy#relation_scope); its data is retained.
  scope :active,   -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }

  before_validation :generate_slug, on: :create

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true, format: { with: /\A[a-z0-9-]+\z/ }
  validates :description, length: { maximum: 500 }, allow_blank: true
  # Optional one-time greeting for new members (NULL/blank = disabled). Rendered
  # through MessageFormatter (same safe Markdown pipeline as messages).
  validates :welcome_message, length: { maximum: 2000 }, allow_blank: true
  validate :avatar_is_image
  validate :avatar_within_size

  # URLs address channels by their stable slug, not the sequential id (readable +
  # non-enumerable). The slug is generated once on create and never regenerated,
  # so a rename never breaks existing links.
  def to_param = slug

  def archived? = archived_at.present?

  # Named seam for read-only: today archival is the only cause, but callers should
  # ask read_only? rather than archived? so other causes can be added later.
  def read_only? = archived?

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

  # Image validation — mirrors Account/Message. MIME detected from the file's ACTUAL
  # bytes (magic numbers), never the spoofable client content_type/filename.
  def avatar_is_image
    return unless avatar.attached?
    return if avatar_detected_type.in?(AVATAR_ALLOWED_TYPES)

    errors.add(:avatar, "must be an image (PNG, JPEG, GIF or WebP)")
  end

  def avatar_within_size
    return unless avatar.attached?
    return if avatar.blob.byte_size <= AVATAR_MAX_BYTES

    errors.add(:avatar, "must be 5 MB or smaller")
  end

  def avatar_detected_type
    attachable = attachment_changes["avatar"]&.attachable
    magic_image_type(attachable) || avatar.blob&.content_type.to_s
  end

  def magic_image_type(attachable)
    case attachable
    when ActionDispatch::Http::UploadedFile, Rack::Test::UploadedFile
      io = attachable.open
      io.rewind
      Marcel::MimeType.for(io)
    when IO, StringIO, File, Tempfile
      attachable.rewind
      Marcel::MimeType.for(attachable)
    end
  rescue StandardError
    nil
  end
end
