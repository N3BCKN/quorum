class CreatePinnedMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :pinned_messages do |t|
      # One SHARED pin per message → unique index enforces "at most one pin", and
      # also serves the panel's "is this message pinned" / join lookups.
      t.references :message, null: false, foreign_key: true, index: { unique: true }
      # Who pinned it (attribution). FK to accounts; indexed so a removed account's
      # pins are cheap to clean up.
      t.references :pinned_by, null: false, foreign_key: { to_table: :accounts }

      t.timestamps
    end
  end
end
