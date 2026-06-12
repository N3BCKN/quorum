# Replaces an account's recovery codes with a fresh batch, invalidating every old
# code (used or not). Used from settings after a password re-auth. Returns true; the
# raw codes (shown once) are exposed via #recovery_codes.
module TwoFactor
  class RegenerateRecoveryCodes
    attr_reader :recovery_codes

    def initialize(account:)
      @account = account
    end

    def call
      @recovery_codes = RecoveryCode.generate_batch_for(@account)
      true
    end
  end
end
