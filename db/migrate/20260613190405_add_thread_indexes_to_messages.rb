class AddThreadIndexesToMessages < ActiveRecord::Migration[8.1]
  # Indexes for THREADS-1, created CONCURRENTLY (no table lock) because `messages` is
  # a hot table. disable_ddl_transaction! is required for concurrent index creation.
  disable_ddl_transaction!

  def change
    # Load a root's replies in chronological order (ThreadPanel): keyset/ordering on
    # (parent_message_id, created_at, id).
    add_index :messages, %i[parent_message_id created_at id],
              name: "index_messages_on_parent_and_cursor",
              algorithm: :concurrently

    # Partial index for the ROOT-ONLY main timeline. Same leading columns/order as
    # index_messages_on_messageable_and_cursor so it serves both the
    # `ORDER BY created_at DESC, id DESC` and the `(created_at, id) < (?, ?)` keyset —
    # the planner matches it because the room-timeline query now carries a literal
    # `parent_message_id IS NULL` predicate. Keeps pagination fast on a thick room.
    add_index :messages, %i[messageable_type messageable_id created_at id],
              name: "index_messages_on_root_messageable_cursor",
              where: "parent_message_id IS NULL",
              algorithm: :concurrently
  end
end
