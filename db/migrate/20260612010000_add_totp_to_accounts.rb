class AddTotpToAccounts < ActiveRecord::Migration[8.1]
  def change
    # Opt-in TOTP second factor for PASSWORD login. All NULL = 2FA off.
    #   totp_secret      — base32 shared secret, stored encrypted at rest via
    #                      EncryptedSecretType (a raw DB read never yields a usable
    #                      secret). NULL until the user starts/confirms enrollment.
    #   totp_enabled_at  — activation timestamp. NULL means NOT active: a secret may
    #                      already be persisted (enrollment confirmed by a code) yet
    #                      login still skips TOTP until the user acknowledges their
    #                      recovery codes and this is set.
    #   last_totp_step   — last accepted TOTP time-step (replay guard). A code whose
    #                      step is <= this is refused, so one code never passes twice.
    add_column :accounts, :totp_secret, :string
    add_column :accounts, :totp_enabled_at, :datetime
    add_column :accounts, :last_totp_step, :bigint
  end
end
