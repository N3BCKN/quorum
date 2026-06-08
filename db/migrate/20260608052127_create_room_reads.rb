class CreateRoomReads < ActiveRecord::Migration[8.1]
  def change
    create_table :room_reads do |t|
      # The composite unique (membership_id, room_id) below already indexes
      # membership_id as a prefix, so skip the default single-column index.
      t.references :membership, null: false, foreign_key: true, index: false
      # room_id needs its own index for fan-out / per-room lookups.
      t.references :room, null: false, foreign_key: true

      # Read cursor. Nullable (a never-opened room has no read), no FK — messages
      # soft-delete only, so this mirrors conversation_participants.last_read_message_id.
      t.bigint :last_read_message_id

      t.timestamps
    end

    add_index :room_reads, [ :membership_id, :room_id ], unique: true
  end
end
