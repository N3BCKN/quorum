# A one-time 2FA backup code. Only the bcrypt DIGEST is persisted (same treatment
# as a password) — the raw code is shown to the user once at generation and is
# never recoverable from the DB. A code is consumed by flipping used_at via a
# single guarded UPDATE in TwoFactor::VerifyChallenge (race-safe).
class RecoveryCode < ApplicationRecord
  belongs_to :account

  # How many codes a batch contains, and the raw-code shape. 10 chars of base32-ish
  # alphanumerics ≈ 51 bits — unguessable, and short enough to type. The raw form is
  # canonicalized (downcased, non-alphanumerics stripped) before hashing so display
  # grouping/whitespace a user types back never affects the match.
  BATCH_SIZE = 10
  RAW_LENGTH = 10

  scope :unused, -> { where(used_at: nil) }

  # Generate a fresh batch for `account`, REPLACING any existing codes. Persists only
  # digests and returns the raw codes (the sole moment they exist in plaintext).
  def self.generate_batch_for(account)
    transaction do
      account.recovery_codes.delete_all
      Array.new(BATCH_SIZE) do
        raw = SecureRandom.alphanumeric(RAW_LENGTH).downcase
        account.recovery_codes.create!(code_digest: BCrypt::Password.create(raw))
        raw
      end
    end
  end

  # Canonical form used for both hashing and verification.
  def self.canonicalize(input)
    input.to_s.gsub(/[^a-z0-9]/i, "").downcase
  end

  def matches?(raw)
    BCrypt::Password.new(code_digest) == self.class.canonicalize(raw)
  end
end
