require "rails_helper"

# Guards the ffprobe parsing that decides ready-vs-failed. Regression: a browser
# MediaRecorder WebM carries an audio stream but NO container duration — the job
# must treat that as valid audio (duration read later from the transcoded MP3),
# not as "couldn't process". Parsing is exercised directly so the test needs no
# ffmpeg/ffprobe binaries.
RSpec.describe TranscodeVoiceNoteJob, type: :job do
  subject(:job) { described_class.new }

  it "runs on the default queue (heavy work, never realtime)" do
    expect(described_class.new.queue_name).to eq("default")
  end

  describe "#probe_media" do
    def stub_ffprobe(json)
      allow(job).to receive(:run_bounded).and_return([ json, "", true ])
    end

    it "accepts an audio stream that declares no duration (live-recorded WebM)" do
      stub_ffprobe(<<~JSON)
        { "streams": [ { "codec_type": "audio", "codec_name": "opus" } ],
          "format": { "format_name": "matroska,webm" } }
      JSON

      result = job.send(:probe_media, "/tmp/whatever.webm")
      expect(result[:has_audio]).to be(true)
      expect(result[:duration]).to be_nil
    end

    it "reads the duration when the container declares one" do
      stub_ffprobe('{ "streams": [ { "codec_type": "audio" } ], "format": { "duration": "2.633" } }')
      expect(job.send(:probe_media, "/tmp/x.mp3")[:duration]).to eq(2.633)
    end

    it "reports no audio for a stream-less / video-only file" do
      stub_ffprobe('{ "streams": [ { "codec_type": "video" } ], "format": {} }')
      expect(job.send(:probe_media, "/tmp/x.mp4")[:has_audio]).to be(false)
    end

    it "reports no audio when the probe fails (broken/unreadable input)" do
      allow(job).to receive(:run_bounded).and_return([ nil, "boom", false ])
      expect(job.send(:probe_media, "/tmp/x")).to eq(has_audio: false, duration: nil)
    end
  end
end
