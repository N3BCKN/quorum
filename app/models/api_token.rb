# A personal API token (GitHub-PAT pattern) belonging to an Account. The token
# acts with the OWNER's permissions — for authorization it *is* the account, with
# `scopes` (read/write) as an extra narrowing on top of the policies, never a
# replacement. There is no separate permission system and (yet) no "bot" concept.
#
# Storage: the DB holds ONLY a SHA-256 digest of the full token plus a plaintext
# `token_prefix` (the visible head, e.g. "qrm_abc123") — never the full token. The
# raw token is returned by .issue once and shown to the user exactly one time.
#
# Why SHA-256 and not bcrypt: the token is high-entropy machine-generated, so it
# needs no work-factor (bcrypt slows brute-force of *low*-entropy human passwords).
# Why no column encryption: a one-way digest is not reversible, so there is nothing
# to decrypt back — unlike Invitation#shareable_token / Account#totp_secret, which
# are encrypted precisely because they must be recovered. An API token is never
# re-displayed, so the digest alone suffices. Lookup (future auth slice) is by
# digest: ApiToken.find_by(token_digest: digest_for(raw)).
class ApiToken < ApplicationRecord
  belongs_to :account

  PREFIX = "qrm_".freeze
  SCOPES = %w[read write].freeze
  # Visible head kept in token_prefix: "qrm_" + 8 chars of the random body.
  PREFIX_LENGTH = PREFIX.length + 8

  validates :name, presence: true, length: { maximum: 255 }
  validates :token_digest, presence: true, uniqueness: true
  validates :token_prefix, presence: true
  validates :scopes, presence: true
  validate  :scopes_within_allowed

  scope :active, -> { where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }

  # Builds (unsaved) a token and returns [api_token, raw]. The raw token exists
  # only here and in the show-once view — the DB only ever holds the digest +
  # prefix. NEVER log or return the raw value after creation.
  def self.issue(account:, name:, scopes:, expires_at: nil)
    raw = "#{PREFIX}#{SecureRandom.urlsafe_base64(32)}"

    token = account.api_tokens.new(
      name: name,
      scopes: Array(scopes) & SCOPES,
      expires_at: expires_at,
      token_prefix: raw[0, PREFIX_LENGTH],
      token_digest: digest_for(raw)
    )

    [ token, raw ]
  end

  def self.digest_for(raw)
    Digest::SHA256.hexdigest(raw.to_s)
  end

  def revoked? = revoked_at.present?
  def expired? = expires_at.present? && expires_at <= Time.current
  def active?  = !revoked? && !expired?

  # Soft-revoke: an odd token is immediately invalid but the row (and its prefix)
  # stays for the user's list and for log/secret-scanner correlation.
  def revoke!
    update!(revoked_at: Time.current) unless revoked?
  end

  def status
    return :revoked if revoked?
    return :expired if expired?

    :active
  end

  private

  def scopes_within_allowed
    return if scopes.blank?

    invalid = scopes - SCOPES
    errors.add(:scopes, "must be one of: #{SCOPES.join(', ')}") if invalid.any?
  end
end
