class CreateBlocks < ActiveRecord::Migration[8.1]
  def change
    create_table :blocks do |t|
      # index: false — the blocker-leading composite unique below already covers
      # any blocker-keyed lookup (blocking? exists check, this account's list).
      t.references :blocker_account, null: false, index: false, foreign_key: { to_table: :accounts }
      # Default index kept: MessageRecipients filters on blocked_account_id
      # ("who blocked the author") on the message fan-out hot path.
      t.references :blocked_account, null: false, foreign_key: { to_table: :accounts }
      t.timestamps
    end

    # One block per ordered pair; serves blocker-leading lookups too.
    add_index :blocks, [ :blocker_account_id, :blocked_account_id ], unique: true
  end
end
