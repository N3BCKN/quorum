class AddSearchToMessages < ActiveRecord::Migration[8.1]
  # Postgres-maintained full-text vector over the message body. STORED generated
  # column means PG recomputes it on every INSERT/UPDATE (so edits are covered)
  # with no callback/trigger to keep in sync. 'simple' config (no stemming) is a
  # literal so the expression is IMMUTABLE, which a generated column requires;
  # it also keeps matching predictable across mixed-language (incl. Polish) content.
  #
  # The GIN index is PARTIAL on `deleted_at IS NULL`: soft-deleted tombstones are
  # never search hits, and the index stays small. A NULL body coalesces to '' →
  # empty tsvector → never matches (voice/image-only messages don't surface).
  #
  # Note: adding a STORED generated column rewrites the table under an ACCESS
  # EXCLUSIVE lock. Fine for the current data size; if `messages` ever grows large
  # this should move to `disable_ddl_transaction!` + `algorithm: :concurrently`.
  def up
    execute <<~SQL.squish
      ALTER TABLE messages
      ADD COLUMN body_tsv tsvector
      GENERATED ALWAYS AS (to_tsvector('simple', coalesce(body, ''))) STORED
    SQL

    add_index :messages, :body_tsv, using: :gin,
              where: "deleted_at IS NULL", name: "index_messages_on_body_tsv"
  end

  def down
    remove_index :messages, name: "index_messages_on_body_tsv"
    remove_column :messages, :body_tsv
  end
end
