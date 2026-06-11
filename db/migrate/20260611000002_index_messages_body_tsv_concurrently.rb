class IndexMessagesBodyTsvConcurrently < ActiveRecord::Migration[8.1]
  # Partial GIN index over the generated `body_tsv` column (soft-deleted rows are
  # never search hits, so the index stays small). Built CONCURRENTLY so it never
  # holds a blocking lock on the hot `messages` table.
  #
  # CONCURRENTLY cannot run inside a transaction, so the DDL transaction is
  # disabled and the migration is NOT atomic. A failed concurrent build leaves an
  # INVALID index behind; if_not_exists / if_exists make a re-run safe.
  disable_ddl_transaction!

  def up
    add_index :messages, :body_tsv, using: :gin,
              where: "deleted_at IS NULL", name: "index_messages_on_body_tsv",
              algorithm: :concurrently, if_not_exists: true
  end

  def down
    remove_index :messages, name: "index_messages_on_body_tsv",
                 algorithm: :concurrently, if_exists: true
  end
end
