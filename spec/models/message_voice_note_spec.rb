require "rails_helper"

# Voice-note attachment validation. Mirrors the image validation discipline
# (spec/models/message_spec.rb): the upload is validated by its ACTUAL bytes
# (magic), never the client-declared content_type — so a spoofed audio/* claim on
# a non-audio payload is rejected. Size is bounded at save time; duration is
# bounded later by TranscodeVoiceNoteJob (ffprobe).
RSpec.describe Message, "voice note", type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(email: "author@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  def new_message(body: nil)
    room.messages.new(author: author, body: body)
  end

  # A stored blob with chosen metadata (exercises the fallback branch: a persisted
  # blob has no pending bytes to magic-probe, so the Active-Storage-identified
  # content_type — itself magic-first — is used).
  def attach_blob(message, content_type:, byte_size: 1.kilobyte, filename: "note.webm")
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("x"), filename: filename, content_type: content_type
    )
    blob.update_columns(byte_size: byte_size)
    message.voice_note.attach(blob)
  end

  describe "presence" do
    it "is valid with a voice note and no body or images" do
      message = new_message
      attach_blob(message, content_type: "audio/webm")
      expect(message).to be_valid
    end
  end

  describe "content type (magic bytes)" do
    it "accepts allowed audio container types" do
      %w[audio/webm video/webm application/ogg audio/mp4 video/mp4 audio/mpeg].each do |type|
        message = new_message
        attach_blob(message, content_type: type)
        expect(message).to be_valid, "expected #{type} to be accepted"
      end
    end

    it "rejects a non-audio attachment" do
      message = new_message(body: "x")
      attach_blob(message, content_type: "application/pdf", filename: "doc.pdf")
      expect(message).not_to be_valid
      expect(message.errors[:voice_note]).to be_present
    end

    it "rejects an upload whose bytes are not audio even when declared audio/webm" do
      # Spoof: an SVG payload uploaded with a forged audio/webm content type and a
      # .webm filename. Detection must use the real bytes (magic), not the claim.
      svg = %(<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"></svg>)
      tempfile = Tempfile.new(%w[evil .webm]).tap { |f| f.binmode; f.write(svg); f.rewind }
      upload = ActionDispatch::Http::UploadedFile.new(
        tempfile: tempfile, filename: "evil.webm", type: "audio/webm"
      )

      message = new_message(body: "x")
      message.voice_note.attach(upload)

      expect(message).not_to be_valid
      expect(message.errors[:voice_note]).to be_present
    ensure
      tempfile&.close!
    end
  end

  describe "size" do
    it "rejects a voice note larger than 10 MB" do
      message = new_message
      attach_blob(message, content_type: "audio/webm", byte_size: 11.megabytes)
      expect(message).not_to be_valid
      expect(message.errors[:voice_note]).to be_present
    end

    it "accepts a voice note at the 10 MB limit" do
      message = new_message
      attach_blob(message, content_type: "audio/webm", byte_size: 10.megabytes)
      expect(message).to be_valid
    end
  end

  describe "status enum" do
    it "exposes prefixed predicates for the player state" do
      message = new_message(body: "x")
      message.voice_note_status = :pending
      expect(message.voice_note_pending?).to be(true)
      expect(message.voice_note_ready?).to be(false)
    end
  end
end
