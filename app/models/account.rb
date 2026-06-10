class Account < ApplicationRecord
  # Avatar attachment rules — mirror Message's image policy (slice 4) but with a
  # smaller cap; an avatar never needs to be as large as a posted image.
  AVATAR_ALLOWED_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  AVATAR_MAX_BYTES = 5.megabytes

  # User-set EMAIL notification toggles persisted in the notification_preferences
  # jsonb. Only the keys with a real delivery path are exposed: NotifyOfflineRecipientsJob
  # reads :direct_messages and :mentions. (The in-app unread badge is independent and
  # always on — it reads no preference.) Keys without a backend are intentionally NOT
  # listed here, so they can never be saved as a working preference.
  NOTIFICATION_KEYS = %w[direct_messages mentions].freeze
  NOTIFICATION_DEFAULTS = {
    "direct_messages" => true,
    "mentions" => true
  }.freeze

  # validations: false — OAuth-only accounts legitimately have no password.
  # Native sign-up enforces password presence in RegistrationsController.
  has_secure_password validations: false

  # Thumb variant is preprocessed off the request path (ProcessAccountAvatarJob);
  # never generate it inline (CLAUDE.md/scalability).
  has_one_attached :avatar do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 160, 160 ]
  end

  has_many :identities, dependent: :destroy
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :channels, through: :memberships
  has_many :owned_channels, class_name: "Channel", foreign_key: :owner_id, dependent: :destroy, inverse_of: :owner
  has_many :authored_messages, class_name: "Message", foreign_key: :author_id, dependent: :destroy, inverse_of: :author
  has_many :conversation_participants, dependent: :destroy
  has_many :conversations, through: :conversation_participants
  has_many :reactions, dependent: :destroy
  has_many :mentions, dependent: :destroy
  # One-directional blocks (lightweight list, NOT a friendship graph). `blocks_made`
  # is this account's own list (the only list it may read/manage); `blocks_against`
  # exists so destroying an account also clears blocks others placed on it.
  has_many :blocks_made, class_name: "Block", foreign_key: :blocker_account_id,
                         dependent: :destroy, inverse_of: :blocker_account
  has_many :blocked_accounts, through: :blocks_made, source: :blocked_account
  has_many :blocks_against, class_name: "Block", foreign_key: :blocked_account_id,
                            dependent: :destroy, inverse_of: :blocked_account
  # Private bookmarks (this account's "Saved" view).
  has_many :saved_messages, dependent: :destroy
  # Pins this account created (attribution). Destroying the account drops the shared
  # pins it placed — consistent with destroying its authored messages/reactions.
  has_many :pinned_messages, class_name: "PinnedMessage", foreign_key: :pinned_by_id,
                             dependent: :destroy, inverse_of: :pinned_by

  enum :status, { online: 0, away: 1, dnd: 2, offline: 3 }, default: :offline

  store_accessor :notification_preferences, *NOTIFICATION_KEYS

  normalizes :email, with: ->(e) { e.strip.downcase }
  normalizes :account_name, with: ->(n) { n.strip.downcase }

  # account_name is chosen later (post-registration onboarding), so it is optional
  # here but must stay unique once set. The charset is restricted to the same handle
  # alphabet the mention pipeline assumes ([a-z0-9._-]) — this is a security invariant,
  # not just cosmetics: MessageFormatter injects the handle into HTML relying on it
  # containing no markup characters (no <>"&). Keep it enforced here.
  validates :account_name,
            uniqueness: { case_sensitive: false },
            format: { with: /\A[a-z0-9._-]+\z/, message: "may only contain lowercase letters, numbers, dots, underscores and hyphens" },
            allow_nil: true
  validates :email,
            presence: true,
            uniqueness: { case_sensitive: false },
            format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 8 }, confirmation: true, allow_nil: true
  validate :avatar_is_image
  validate :avatar_within_size

  # A login method is the native password OR a linked OAuth Identity. The settings
  # UI must never let an Account remove its *last* method (would lock them out).
  def login_method_count
    identities.count + (password_digest? ? 1 : 0)
  end

  def can_unlink_identity?
    login_method_count > 1
  end

  # True when THIS account has blocked `other` (directed: blocker → blocked).
  def blocking?(other)
    other.present? && blocks_made.exists?(blocked_account_id: other.id)
  end

  # Boolean read of a notification toggle, falling back to the documented default.
  def notification_pref?(key)
    key = key.to_s
    value = notification_preferences[key]
    return ActiveModel::Type::Boolean.new.cast(value) unless value.nil?

    NOTIFICATION_DEFAULTS.fetch(key, false)
  end

  private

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

  # MIME type detected from the file's ACTUAL bytes (magic numbers), never the
  # client-declared content_type/filename (both spoofable). Mirrors Message.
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
