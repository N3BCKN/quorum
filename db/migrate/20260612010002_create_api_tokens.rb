class CreateApiTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :api_tokens do |t|
      t.references :account, null: false, foreign_key: true   # indexes account_id

      t.string   :token_digest, null: false                   # SHA-256 of the full token (never the token itself)
      t.string   :token_prefix, null: false                   # plaintext head, e.g. "qrm_abc123" — recognition / secret-scanning
      t.string   :name,         null: false                   # user-supplied label
      t.string   :scopes, array: true, null: false, default: [ "read" ]

      t.datetime :last_used_at                                 # written lazily by the future auth slice
      t.datetime :expires_at                                  # NULL = never expires
      t.datetime :revoked_at                                  # NULL = active (soft-revoke)

      t.timestamps

      t.index :token_digest, unique: true                     # lookup key (future auth slice)
      t.index :token_prefix                                   # quick narrowing / secret-scanner correlation
    end
  end
end
