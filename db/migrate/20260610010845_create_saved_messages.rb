class CreateSavedMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :saved_messages do |t|
      t.references :account, null: false, foreign_key: true
      t.references :message, null: false, foreign_key: true

      t.timestamps
    end

    # A message is saved at most once per account (toggle uniqueness). This composite
    # also serves the "is this saved by me" preload (WHERE account_id = ? AND message_id IN (...)).
    add_index :saved_messages, %i[account_id message_id], unique: true
    # The "Saved" list is ordered newest-first per account — keyset on (account_id, created_at, id).
    add_index :saved_messages, %i[account_id created_at id]
  end
end
