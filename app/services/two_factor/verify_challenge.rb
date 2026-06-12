# Resolves the login-time second factor: tries the submitted value as a TOTP code
# first (with drift + replay guard), then as a one-time recovery code. The account is
# already resolved from the signed pending token by the caller; this only decides
# whether the factor is satisfied. Returns true on success, false with #error.
module TwoFactor
  class VerifyChallenge
    attr_reader :error

    def initialize(account:, code:)
      @account = account
      @code = code.to_s.strip
    end

    def call
      return invalid if @account.nil? || @code.blank?
      return true if verify_totp
      return true if consume_recovery_code

      invalid
    end

    private

    # Accept a valid TOTP whose step advances past the last accepted one (replay
    # guard), then persist the new step. Advancing last_totp_step also self-
    # invalidates any outstanding :totp_challenge token.
    def verify_totp
      step = Account.verify_totp(secret: @account.totp_secret, code: @code, after_step: replay_floor)
      return false unless step

      @account.update!(last_totp_step: step)
      true
    end

    # The replay guard must never fall open for an enabled account. Normally
    # last_totp_step is seeded at enrollment, but if it were ever nil, fall back to a
    # floor at enrollment time so no pre-enrollment code (and no unbounded "any code")
    # can pass — fail closed, not open.
    def replay_floor
      return @account.last_totp_step if @account.last_totp_step
      return unless @account.totp_enabled_at

      @account.totp_enabled_at.to_i / TwoFactorAuthenticatable::INTERVAL
    end

    # Match the code against the account's unused recovery codes (bcrypt scan over a
    # handful of rows), then consume it with a single guarded UPDATE so two concurrent
    # submissions of the same code can never both win.
    def consume_recovery_code
      candidate = @account.recovery_codes.unused.detect { |rc| rc.matches?(@code) }
      return false unless candidate
      return false unless RecoveryCode.where(id: candidate.id, used_at: nil).update_all(used_at: Time.current) == 1

      # Out-of-band alert: a leaked backup code is valid until used, so tell the owner
      # the moment one is spent (off the request path).
      SecurityNotificationMailer.with(account: @account).recovery_code_used.deliver_later
      true
    end

    def invalid
      @error = "That code is incorrect or expired."
      false
    end
  end
end
