class Account < ApplicationRecord
  # Opt-in TOTP 2FA for password login (totp_secret/totp_enabled_at/last_totp_step +
  # recovery_codes). Encrypts the secret, defines two_factor_enabled?, the
  # :totp_challenge signed token, and the verify helpers.
  include TwoFactorAuthenticatable

  # Avatar attachment rules — mirror Message's image policy (slice 4) but with a
  # smaller cap; an avatar never needs to be as large as a posted image.
  AVATAR_ALLOWED_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  AVATAR_MAX_BYTES = 5.megabytes

  # Profile banner (cover image) — same content policy as the avatar but a larger
  # cap, since a wide cover legitimately carries more pixels than a 160px tile.
  BANNER_ALLOWED_TYPES = AVATAR_ALLOWED_TYPES
  BANNER_MAX_BYTES = 8.megabytes

  # Caps for the free-text profile fields. All optional — empty is always valid;
  # these only bound how much a filled field may hold (display-only data).
  BIO_MAX_LENGTH = 600
  CUSTOM_STATUS_MAX_LENGTH = 80
  LOCATION_MAX_LENGTH = 100
  PROFILE_URL_MAX_LENGTH = 2048
  # Earliest plausible birth year — a soft sanity floor, not an age gate.
  MIN_BIRTH_YEAR = 1900

  # User-set EMAIL notification toggles persisted in the notification_preferences
  # jsonb. Only the keys with a real delivery path are exposed: NotifyOfflineRecipientsJob
  # reads :direct_messages and :mentions. (The in-app unread badge is independent and
  # always on — it reads no preference.) Keys without a backend are intentionally NOT
  # listed here, so they can never be saved as a working preference.
  # thread_replies (THREADS-3): email me when someone replies to a thread I started,
  # even without an @-mention. Delivered by NotifyOfflineRecipientsJob#notify_thread_author
  # (offline-gated + throttled like the others); the in-app signal is the thread new-dot,
  # which is always on (reads no preference, like the unread badge).
  NOTIFICATION_KEYS = %w[direct_messages mentions thread_replies].freeze
  NOTIFICATION_DEFAULTS = {
    "direct_messages" => true,
    "mentions" => true,
    "thread_replies" => true
  }.freeze

  # validations: false — OAuth-only accounts legitimately have no password.
  # Native sign-up enforces password presence in RegistrationsController.
  has_secure_password validations: false

  # Rails 8 native signed token for email confirmation — NO DB column, no random
  # token persisted. The block's return value is mixed into the signature, so:
  #   (a) the token is invalidated if the email changes (an email change clears
  #       email_confirmed_at — see reset_email_confirmation_on_email_change), and
  #   (b) the token becomes single-use: the moment confirm_email! sets
  #       email_confirmed_at, any outstanding token stops verifying (its embedded
  #       value no longer matches), so a replay lands on "already confirmed".
  # Expires after 24h regardless.
  generates_token_for :email_confirmation, expires_in: 24.hours do
    email_confirmed_at&.to_i
  end

  # Thumb variant is preprocessed off the request path (ProcessAccountAvatarJob);
  # never generate it inline (CLAUDE.md/scalability).
  has_one_attached :avatar do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 160, 160 ]
  end

  # The :display variant is preprocessed off the request path (ProcessAccountBannerJob).
  # resize_to_limit keeps the original aspect ratio (a cover, not a fixed tile).
  has_one_attached :banner do |attachable|
    attachable.variant :display, resize_to_limit: [ 1600, 500 ]
  end

  has_many :identities, dependent: :destroy
  has_many :sessions, dependent: :destroy
  # Personal API tokens (GitHub-PAT pattern). Each acts with THIS account's
  # permissions; the DB holds only a digest + prefix, never the raw token.
  has_many :api_tokens, dependent: :destroy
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

  # URLs address accounts by their global handle, not the sequential id (readable +
  # non-enumerable). account_name is set in onboarding and is optional, so an
  # account that hasn't chosen one yet falls back to its id — such accounts have no
  # handle to be non-enumerable about and are not real, contentful profiles.
  def to_param = account_name.presence || id.to_s

  # Resolve a URL param produced by #to_param back to an account. The handle is
  # tried first; the id branch is deliberately SCOPED to handle-less accounts so a
  # handle-bearing account is reachable ONLY by its handle, never by its sequential
  # id — that is what stops id enumeration. A numeric handle therefore shadows the
  # matching id (handle wins), and AccountPolicy still authorizes every lookup.
  def self.from_param!(param)
    find_by(account_name: param) || where(account_name: nil).find_by!(id: param)
  end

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
  validate :banner_is_image
  validate :banner_within_size

  # Optional profile fields. All allow_blank/allow_nil — an empty profile is valid
  # and renders nothing; these only bound a *filled* value.
  validates :bio, length: { maximum: BIO_MAX_LENGTH }, allow_blank: true
  validates :custom_status, length: { maximum: CUSTOM_STATUS_MAX_LENGTH }, allow_blank: true
  validates :location, length: { maximum: LOCATION_MAX_LENGTH }, allow_blank: true
  validates :birth_year,
            numericality: {
              only_integer: true,
              greater_than: MIN_BIRTH_YEAR,
              less_than_or_equal_to: ->(_record) { Date.current.year }
            },
            allow_nil: true
  validates :timezone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }, allow_blank: true
  # Professional links are user content rendered into href attributes. The scheme
  # guard (http/https only) is the security invariant — it rejects javascript:/data:
  # URIs that would otherwise execute when clicked. allow_blank keeps them optional.
  # Full-string match: must be an http(s) URL with no embedded whitespace. The
  # scheme guard rejects javascript:/data: (the XSS invariant); anchoring at both
  # ends (\A…\z) and forbidding whitespace blocks newline-smuggling tricks before
  # the value ever reaches an href attribute.
  PROFILE_URL_FORMAT = %r{\Ahttps?://\S+\z}i
  validates :website_url, :github_url, :linkedin_url,
            format: { with: PROFILE_URL_FORMAT, message: "must be a valid http:// or https:// URL" },
            length: { maximum: PROFILE_URL_MAX_LENGTH },
            allow_blank: true
  validate :professional_link_hosts

  # If a persisted account's email actually changes, the old address is no longer a
  # confirmed one — clear the flag so the confirmed-email gate re-engages and any
  # outstanding confirmation token is invalidated. Sending a fresh confirmation mail
  # is the caller's job (mailers fire from controllers/services, never the model —
  # consistent with CreateInvitation, not Invitation). NOTE: when an email-change
  # path is added (none exists today), it MUST enqueue EmailConfirmationMailer after
  # save. No-op on create (a new record has no prior email).
  before_save :reset_email_confirmation_on_email_change

  # A login method is the native password OR a linked OAuth Identity. The settings
  # UI must never let an Account remove its *last* method (would lock them out).
  def login_method_count
    identities.count + (password_digest? ? 1 : 0)
  end

  def can_unlink_identity?
    login_method_count > 1
  end

  # Email confirmation state. email_confirmed_at NULL = not yet confirmed.
  def email_confirmed?
    email_confirmed_at.present?
  end

  # Mark the email confirmed. Idempotent (already-confirmed is a no-op success).
  # update_column is deliberate: this is a pure state flip on an already-valid row;
  # it skips re-running the avatar/banner/profile validations and the email-change
  # callback. Do NOT broaden to update! (would spuriously re-validate).
  def confirm_email!
    return true if email_confirmed?

    update_column(:email_confirmed_at, Time.current)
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

  def reset_email_confirmation_on_email_change
    return unless persisted? && will_save_change_to_email? && email_confirmed?

    self.email_confirmed_at = nil
  end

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

  # Banner mirrors the avatar's content policy: type detected from the file's
  # actual bytes (magic numbers), never the spoofable client-declared type.
  def banner_is_image
    return unless banner.attached?
    return if banner_detected_type.in?(BANNER_ALLOWED_TYPES)

    errors.add(:banner, "must be an image (PNG, JPEG, GIF or WebP)")
  end

  def banner_within_size
    return unless banner.attached?
    return if banner.blob.byte_size <= BANNER_MAX_BYTES

    errors.add(:banner, "must be 8 MB or smaller")
  end

  # Soft host check: when a GitHub/LinkedIn link is filled it should actually point
  # at that provider (a real URL, not just any https:// page). website_url is free.
  # Scheme/format is already enforced above; this only narrows the host.
  def professional_link_hosts
    {
      github_url: "github.com",
      linkedin_url: "linkedin.com"
    }.each do |attr, host|
      value = public_send(attr)
      next if value.blank?

      uri = begin
        URI.parse(value)
      rescue URI::InvalidURIError
        nil
      end
      next if uri&.host&.downcase&.then { |h| h == host || h.end_with?(".#{host}") }

      errors.add(attr, "must be a #{host} link")
    end
  end

  # MIME type detected from the file's ACTUAL bytes (magic numbers), never the
  # client-declared content_type/filename (both spoofable). Mirrors Message.
  def avatar_detected_type
    attachable = attachment_changes["avatar"]&.attachable
    magic_image_type(attachable) || avatar.blob&.content_type.to_s
  end

  def banner_detected_type
    attachable = attachment_changes["banner"]&.attachable
    magic_image_type(attachable) || banner.blob&.content_type.to_s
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
