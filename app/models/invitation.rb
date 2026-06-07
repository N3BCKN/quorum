# An invitation grants access to a (private) Channel as a plain :member.
#
# There is intentionally NO role column: the absence is the structural guarantee
# that an invitation can never grant moderator/admin (escalation) — acceptance
# always creates a member. Banning is enforced at acceptance time (AcceptInvitation).
#
# Two modes:
#   - LINK  (email nil)     — multi-use up to max_uses; raw token kept in
#                             shareable_token so the panel can re-display/copy it.
#   - EMAIL (email present)  — single-use (max_uses == 1), scoped to that address;
#                             raw token is delivered in the email and NEVER stored
#                             (only its SHA256 digest is persisted).
#
# Lookup is always by digest: Invitation.find_by(token_digest: digest_for(raw)).
class Invitation < ApplicationRecord
  belongs_to :channel
  belongs_to :inviter, class_name: "Account"
  belongs_to :accepted_by, class_name: "Account", optional: true

  # The raw link token is recoverable (for panel re-display) but encrypted at
  # rest, so a DB read alone never yields a redeemable link. Email-invite tokens
  # are never stored here at all (digest only).
  attribute :shareable_token, EncryptedTokenType.new

  normalizes :email, with: ->(e) { e.strip.downcase }

  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at, presence: true
  validates :max_uses, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :uses_count, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_nil: true
  # An email invite is a single-use credential addressed to one person.
  validates :max_uses, numericality: { equal_to: 1 }, if: :email_invite?

  scope :active, -> { where("expires_at > ?", Time.current).where("uses_count < max_uses") }

  # Builds (unsaved) an invitation and returns [invitation, raw_token].
  # The raw token exists only here and (for email invites) in the mailer — the DB
  # only ever holds the digest.
  def self.issue(channel:, inviter:, email: nil, max_uses: nil, expires_in: nil)
    raw = SecureRandom.urlsafe_base64(32)
    link = email.blank?

    invitation = new(
      channel: channel,
      inviter: inviter,
      email: email.presence,
      token_digest: digest_for(raw),
      shareable_token: (raw if link),
      max_uses: link ? (max_uses.presence || DEFAULT_LINK_MAX_USES) : 1,
      expires_at: Time.current + (expires_in || DEFAULT_EXPIRES_IN)
    )

    [ invitation, raw ]
  end

  def self.digest_for(raw)
    Digest::SHA256.hexdigest(raw.to_s)
  end

  DEFAULT_LINK_MAX_USES = 25
  DEFAULT_EXPIRES_IN = 7.days

  def link_invite? = email.blank?
  def email_invite? = email.present?

  def expired? = expires_at.nil? || expires_at <= Time.current
  def exhausted? = uses_count >= max_uses
  def redeemable? = !expired? && !exhausted?
end
