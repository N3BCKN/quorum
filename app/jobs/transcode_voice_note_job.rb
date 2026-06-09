require "open3"
require "json"
require "tempfile"

# Normalizes a message's raw browser recording to a single web format (MP3 mono
# ~64 kbps) OFF the request path and OFF the Action Cable path (CLAUDE.md /
# scalability: heavy work never blocks message delivery — runs on the `default`
# queue, NOT `realtime`). The message is already delivered with a "processing"
# player; this job re-attaches the normalized file in place and broadcasts a row
# replace so the player flips to playable (or to a failed state).
#
# Resource exhaustion guards (scalability): ffprobe rejects anything with no audio
# stream or over the length cap before we spend CPU; ffmpeg hard-caps output length
# (-t) and the whole transcode runs under a wall-clock timeout (a long/crafted file
# can't pin a worker). Input bytes are already bounded by MAX_VOICE_UPLOAD_BYTES.
#
# Idempotent: operates on an id; a message already :ready, gone, or without a voice
# note is a safe no-op.
class TranscodeVoiceNoteJob < ApplicationJob
  queue_as :default

  MAX_VOICE_SECONDS = 120
  TRANSCODE_TIMEOUT_SECONDS = 30
  PROBE_TIMEOUT_SECONDS = 10
  AUDIO_BITRATE = "64k".freeze

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil? || !message.voice_note.attached? || message.voice_note_ready?

    message.voice_note.blob.open do |source|
      probe = probe_media(source.path)
      # Authoritative audio gate: reject anything without an audio stream (covers a
      # spoofed container that passed the magic-byte check, or a video-only file).
      unless probe[:has_audio]
        fail_transcode(message)
        return
      end
      # Reject early when the container DECLARES a length over the cap (saves CPU).
      # A MediaRecorder WebM usually declares NO duration — that's fine: ffmpeg's
      # `-t` and the wall-clock timeout below are the real resource bounds, and the
      # true length is read from the transcoded MP3 afterwards.
      if probe[:duration] && probe[:duration] > MAX_VOICE_SECONDS
        fail_transcode(message)
        return
      end

      transcoded = transcode_to_mp3(source.path)
      if transcoded.nil?
        fail_transcode(message)
        return
      end

      begin
        # The normalized MP3 always carries a reliable duration even when the source
        # container didn't; fall back to the source's declared duration, then 0.
        duration = probe_media(transcoded.path)[:duration] || probe[:duration] || 0
        transcoded.rewind
        # Re-attach in place — Active Storage purges the previous (raw) blob, so we
        # only ever store/serve the normalized MP3.
        message.voice_note.attach(
          io: transcoded,
          filename: "voice-note.mp3",
          content_type: "audio/mpeg"
        )
        message.update!(voice_note_duration_ms: (duration * 1000).round, voice_note_status: :ready)
      ensure
        transcoded.close!
      end
    end

    # Flip the already-delivered "processing" player to playable (or failed) for every
    # subscriber. Reuses the existing replace path (Room + DM, both components).
    BroadcastMessageUpdateJob.perform_later(message.id)
  end

  private

  # Probes a media file: { has_audio: Boolean, duration: Float|nil }. duration is nil
  # when the container doesn't declare one (common for live-recorded WebM) or on a
  # probe failure/timeout.
  def probe_media(path)
    out, _err, ok = run_bounded(
      [ "ffprobe", "-v", "error", "-show_format", "-show_streams", "-of", "json", path ],
      PROBE_TIMEOUT_SECONDS
    )
    return { has_audio: false, duration: nil } unless ok

    data = JSON.parse(out)
    has_audio = Array(data["streams"]).any? { |s| s["codec_type"] == "audio" }
    raw = data.dig("format", "duration")
    { has_audio: has_audio, duration: raw.present? ? raw.to_f : nil }
  rescue JSON::ParserError
    { has_audio: false, duration: nil }
  end

  # Transcodes to MP3 (mono, 64 kbps), dropping any video track (-vn) and hard-capping
  # length (-t). Returns an open Tempfile on success, nil on failure/timeout.
  def transcode_to_mp3(input_path)
    output = Tempfile.new([ "voice-note", ".mp3" ], binmode: true)
    _out, _err, ok = run_bounded(
      [ "ffmpeg", "-nostdin", "-y", "-i", input_path,
        "-vn", "-ac", "1", "-b:a", AUDIO_BITRATE, "-t", MAX_VOICE_SECONDS.to_s,
        "-f", "mp3", output.path ],
      TRANSCODE_TIMEOUT_SECONDS
    )

    if ok && output.size.positive?
      output.rewind
      output
    else
      output.close!
      nil
    end
  end

  def fail_transcode(message)
    message.update!(voice_note_status: :failed)
    BroadcastMessageUpdateJob.perform_later(message.id)
  end

  # Runs a command (array argv — never a shell string, so no interpolation/injection)
  # under a wall-clock timeout. On timeout the process is killed so it can't pin a
  # worker. Returns [stdout, stderr, success_boolean].
  def run_bounded(cmd, timeout)
    Open3.popen3(*cmd) do |stdin, stdout, stderr, wait_thr|
      stdin.close
      out = +""
      err = +""
      readers = [ Thread.new { out << stdout.read }, Thread.new { err << stderr.read } ]

      unless wait_thr.join(timeout)
        Process.kill("KILL", wait_thr.pid)
        readers.each(&:kill)
        return [ out, err, false ]
      end

      readers.each(&:join)
      [ out, err, wait_thr.value.success? ]
    end
  rescue Errno::ENOENT, Errno::ESRCH
    [ nil, nil, false ]
  end
end
