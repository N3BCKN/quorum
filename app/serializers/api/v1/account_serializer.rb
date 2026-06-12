module Api
  module V1
    # Explicit public projection of an Account — this IS the API contract. ONLY the fields
    # listed here are exposed. Never call as_json/to_json on the model: a column added
    # later (a new secret, a private flag) must not leak automatically. Sensitive fields
    # (password_digest, totp_secret, last_totp_step, ...) are absent by construction.
    class AccountSerializer
      def initialize(account)
        @account = account
      end

      def as_json(*)
        {
          id: @account.id,
          account_name: @account.account_name,
          email: @account.email,
          status: @account.status,                 # enum label string ("online"/"away"/…)
          created_at: @account.created_at.iso8601
        }
      end
    end
  end
end
