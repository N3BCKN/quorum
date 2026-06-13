# rotp is an external gem (not Zeitwerk-autoloaded) and this concern dereferences
# ROTP at load time (INTERVAL below), so require it explicitly here rather than
# relying on Bundler load order — otherwise a worker that loads Account before the
# gem is required (Sidekiq) blows up with `uninitialized constant ...::ROTP`.
require "rotp"

# Opt-in TOTP (RFC 6238) second factor for an Account's PASSWORD login.
#
# State lives in three columns (see AddTotpToAccounts): totp_secret (encrypted),
# totp_enabled_at (NULL = inactive), last_totp_step (replay guard). Enrollment is
# two-phase: a code proves the authenticator works (secret persisted) and only a
# later explicit acknowledgement of the recovery codes sets totp_enabled_at. Login
# consults two_factor_enabled? — so a persisted-but-not-activated secret never gates
# sign-in. OAuth login intentionally ignores all of this (the provider is the second
# factor); only password login is gated.
module TwoFactorAuthenticatable
  extend ActiveSupport::Concern

  # Shown in the authenticator app next to the account. Matches the product name.
  ISSUER = "Quorum"
  # TOTP interval (seconds). rotp's default; named here for the replay math.
  INTERVAL = ROTP::DEFAULT_INTERVAL
  # Clock-skew tolerance: accept the code from one step on either side (±30s).
  DRIFT_SECONDS = INTERVAL

  included do
    # Encrypted at rest — a raw DB read never yields a usable secret.
    attribute :totp_secret, EncryptedSecretType.new

    has_many :recovery_codes, dependent: :destroy

    # The short-lived "pending 2FA" token handed out after a correct password and
    # redeemed on the challenge page. Embedding last_totp_step makes it self-
    # invalidating: the instant a code is accepted (last_totp_step changes) any
    # outstanding challenge token stops verifying. Same idiom as :email_confirmation.
    generates_token_for :totp_challenge, expires_in: 10.minutes do
      last_totp_step
    end
  end

  class_methods do
    # A fresh base32 shared secret (what the QR/manual-entry encodes).
    def generate_totp_secret
      ROTP::Base32.random
    end

    def build_totp(secret)
      ROTP::TOTP.new(secret, issuer: ISSUER)
    end

    # Verify `code` against `secret`, honoring ±1-step drift and refusing any step at
    # or before `after_step` (replay). Returns the accepted step (Integer) or nil.
    def verify_totp(secret:, code:, after_step: nil)
      return if secret.blank? || code.blank?

      after = after_step ? Time.at(after_step * INTERVAL) : nil
      timestamp = build_totp(secret).verify(
        code.to_s.strip,
        drift_behind: DRIFT_SECONDS,
        drift_ahead: DRIFT_SECONDS,
        after: after
      )
      return if timestamp.nil?

      step = timestamp / INTERVAL
      # Belt-and-suspenders: rotp's `after:` already excludes <= after_step; re-check
      # so the replay guard holds even if that argument is ever dropped.
      step if after_step.nil? || step > after_step
    end
  end

  # Active only once the user has confirmed a code AND acknowledged recovery codes.
  def two_factor_enabled?
    totp_enabled_at?
  end

  def totp_provisioning_uri(secret)
    self.class.build_totp(secret).provisioning_uri(email)
  end

  def unused_recovery_codes
    recovery_codes.unused
  end
end
