class CreateMessages < ActiveRecord::Migration[8.0]
  def change
    create_table :messages do |t|
      # Polymorphic over Room now; Conversation (DM) joins later with no migration.
      t.string :messageable_type, null: false
      t.bigint :messageable_id, null: false
      t.references :author, null: false, foreign_key: { to_table: :accounts }
      t.text :body
      t.datetime :edited_at
      t.datetime :deleted_at

      t.timestamps
    end

    # Keyset/cursor pagination index — exact column order for
    # `WHERE (messageable_type, messageable_id) = (?, ?) AND (created_at, id) < (?, ?)`.
    add_index :messages,
              [ :messageable_type, :messageable_id, :created_at, :id ],
              name: "index_messages_on_messageable_and_cursor"

    # Soft-delete filtering (the `kept` scope on a hot table).
    add_index :messages, :deleted_at
  end
end
