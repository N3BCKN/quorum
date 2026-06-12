# Confirms a candidate TOTP secret with a first code and persists it, then mints the
# recovery-code batch. Deliberately does NOT set totp_enabled_at — the account is not
# yet protected; activation waits for an explicit "I saved my recovery codes" step
# (Settings::TwoFactorsController#activate). last_totp_step is seeded from the
# confirming code so that same code cannot be replayed on the login challenge.
#
# Returns true on success (raw codes exposed via #recovery_codes, the only moment
# they exist in plaintext); false with #error otherwise.
module TwoFactor
  class Enable
    attr_reader :recovery_codes, :error

    def initialize(account:, secret:, code:)
      @account = account
      @secret = secret
      @code = code
    end

    def call
      step = Account.verify_totp(secret: @secret, code: @code)
      unless step
        @error = "That code is incorrect or expired. Scan the QR again and retry."
        return false
      end

      @account.transaction do
        @account.update!(totp_secret: @secret, last_totp_step: step)
        @recovery_codes = RecoveryCode.generate_batch_for(@account)
      end
      true
    end
  end
end
