class CreateConversations < ActiveRecord::Migration[8.1]
  def change
    create_table :conversations do |t|
      t.integer :kind, null: false, default: 0
      # Canonical dedup key for a 1:1 (sorted account ids, e.g. "3-7"); NULL for
      # groups. Postgres treats NULLs as distinct, so many groups coexist under
      # the unique index while direct pairs collapse to one row.
      t.string :participants_key

      t.timestamps
    end

    add_index :conversations, :participants_key, unique: true
  end
end
