class AddParentMessageToMessages < ActiveRecord::Migration[8.1]
  # Threads (THREADS-1) — flat, single-level replies. A reply is an ordinary Message
  # with parent_message_id set to its ROOT message (NULL = a root/main-stream message).
  # Single-level is enforced server-side (Message validations), not by the schema.
  #
  # Columns only here (metadata-only adds: nullable bigint, integer with a constant
  # default, nullable datetime — no table rewrite on the hot `messages` table). The
  # supporting indexes are created CONCURRENTLY in a separate migration so this one
  # can stay transactional.
  def change
    # Self-referential FK. on_delete is intentionally the default (restrict) and inert:
    # messages are soft-deleted (deleted_at), never hard-destroyed, so it never fires.
    add_reference :messages, :parent_message, null: true, foreign_key: { to_table: :messages }, index: false

    # Denormalized reply counters on the ROOT message, maintained in the create
    # pipeline (CreateRoomMessage) — never COUNT(*) on the read path (scalability).
    # Drives the "N replies · last reply …" indicator in the main timeline.
    add_column :messages, :replies_count, :integer, null: false, default: 0
    add_column :messages, :last_reply_at, :datetime, null: true
  end
end
