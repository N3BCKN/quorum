class AddVoiceNoteToMessages < ActiveRecord::Migration[8.1]
  def change
    # Both nullable: NULL = this message has no voice note (the common case).
    # status drives the player state — pending (transcoding), ready (playable),
    # failed (bad/too-long/transcode error). Set to pending at send time, flipped
    # by TranscodeVoiceNoteJob. duration_ms (from ffprobe) renders the "0:14" label.
    add_column :messages, :voice_note_status, :integer
    add_column :messages, :voice_note_duration_ms, :integer
    # NOT VALID: adding the constraint takes only a brief ACCESS EXCLUSIVE metadata
    # lock (no full-table scan). It is validated separately in
    # ValidateDeferredConstraints under a weaker SHARE UPDATE EXCLUSIVE lock.
    add_check_constraint :messages, "voice_note_status IN (0, 1, 2)",
                         name: "messages_voice_note_status_range", validate: false
  end
end
