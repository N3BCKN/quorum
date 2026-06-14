class CreateThreadReads < ActiveRecord::Migration[8.1]
  # THREADS-3 — per-thread "new replies" read marker. ONE row per (participant, thread
  # root): the timestamp of the participant's last visit to that thread panel. A reply
  # newer than this marker is "new" for them. Deliberately lightweight — NOT a Redis
  # per-thread unread counter (that would be over-engineering for this phase); the main
  # room unread stays the source of truth for the room badge, untouched by thread replies.
  #
  # Keyed by account_id (a thread participant is a person; the root_message already
  # scopes the thread to its room/channel, so no membership_id is needed here).
  def change
    create_table :thread_reads do |t|
      t.references :account, null: false, foreign_key: true
      # The thread's ROOT message (parent_message_id IS NULL). Restrict on delete is
      # inert: messages are soft-deleted, never hard-destroyed.
      t.references :root_message, null: false,
                   foreign_key: { to_table: :messages }, index: true
      t.datetime :last_read_at, null: false
      t.timestamps
    end

    # One marker per participant per thread; also the lookup key for the load-time
    # batch ("does this viewer have unseen replies in these roots?").
    add_index :thread_reads, [ :account_id, :root_message_id ], unique: true
  end
end
