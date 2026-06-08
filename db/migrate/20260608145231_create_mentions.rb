class CreateMentions < ActiveRecord::Migration[8.1]
  def change
    create_table :mentions do |t|
      t.references :message, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true

      t.timestamps
    end

    # One mention per (message, account): a handle typed twice resolves once, and
    # ResolveMentions can insert_all idempotently on retry.
    add_index :mentions, %i[message_id account_id], unique: true
  end
end
