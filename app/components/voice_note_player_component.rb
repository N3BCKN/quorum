# Renders a message's voice note. Shared by MessageComponent (rooms) and
# DmMessageComponent (DMs) so the player looks identical in both. The markup is
# viewer-agnostic — same component at first paint and on the broadcast replace that
# flips :pending → :ready once TranscodeVoiceNoteJob finishes (lazy, like image
# variants). Bytes are fetched on demand from the authorizing MessageVoiceNotes
# controller, never inline.
class VoiceNotePlayerComponent < ApplicationComponent
  def initialize(message:)
    @message = message
  end

  def src
    helpers.message_voice_note_path(@message)
  end

  # "m:ss" for the player label, from the ffprobe duration the job stored. Falls
  # back to "0:00" before the duration is known.
  def duration_label
    total = (@message.voice_note_duration_ms.to_i / 1000.0).round
    minutes, seconds = total.divmod(60)
    format("%d:%02d", minutes, seconds)
  end
end
