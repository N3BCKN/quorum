class CreateRecoveryCodes < ActiveRecord::Migration[8.1]
  def change
    # One-time backup codes for 2FA: used when the authenticator device is lost.
    # Only the bcrypt DIGEST is stored (like password_digest) — the raw code is shown
    # to the user exactly once at generation and is never recoverable from the DB.
    # Consumption flips used_at via a single guarded UPDATE (race-safe). The default
    # account_id index also serves the small per-account "unused codes" scan.
    create_table :recovery_codes do |t|
      t.references :account, null: false, foreign_key: true
      t.string :code_digest, null: false
      t.datetime :used_at

      t.timestamps
    end
  end
end
