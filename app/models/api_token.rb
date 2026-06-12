# A personal API token (GitHub-PAT pattern) belonging to an Account. The token
# acts with the OWNER's permissions — for authorization it *is* the account, with
# `scopes` (read/write) as an extra narrowing on top of the policies, never a
# replacement. There is no separate permission system and (yet) no "bot" concept.
#
# Storage: the DB holds ONLY a SHA-256 digest of the full token plus a plaintext
# `token_prefix` — never the full token. The prefix is "qrm_" + an INDEPENDENT random
# lookup id (NOT a slice of the secret), so it is safe to show in the UI, logs, and
# secret scanners: disclosing it leaks zero bits of the secret body, which keeps its
# full 256-bit entropy. The raw token is returned by .issue once and shown exactly once.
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
  # An independent public lookup id (NOT derived from the secret) kept in token_prefix.
  LOOKUP_LENGTH = 8
  # Total length of token_prefix ("qrm_" + lookup), so auth recovers it via raw[0, PREFIX_LENGTH].
  PREFIX_LENGTH = PREFIX.length + LOOKUP_LENGTH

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
    # Two INDEPENDENT random segments: a public lookup id (stored plaintext in
    # token_prefix, used for the DB lookup) and a 256-bit secret body that is only ever
    # stored hashed. Because they are independent, leaking the prefix reveals nothing
    # about the secret. raw = "qrm_" + lookup + secret, so raw[0, PREFIX_LENGTH] is
    # exactly "qrm_" + lookup and the rest is the secret.
    lookup = SecureRandom.alphanumeric(LOOKUP_LENGTH)
    raw = "#{PREFIX}#{lookup}#{SecureRandom.urlsafe_base64(32)}"

    token = account.api_tokens.new(
      name: name,
      scopes: Array(scopes) & SCOPES,
      expires_at: expires_at,
      token_prefix: "#{PREFIX}#{lookup}",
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
