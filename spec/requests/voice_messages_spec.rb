require "rails_helper"

# Voice-note send path. Proves that posting a recording (a) persists the message
# with the :pending player state and enqueues the heavy transcode on the DEFAULT
# queue (never realtime — it must not block delivery), and (b) is gated by the
# SAME MessagePolicy#create? as text: no write permission → no message, no transcode.
RSpec.describe "Voice messages", type: :request do
  include ActiveJob::TestHelper

  let(:owner)  { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member) { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:open_room)   { channel.rooms.create!(name: "Open") }
  let(:locked_room) { channel.rooms.create!(name: "Closed", post_policy: :locked) }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  def voice_upload
    Rack::Test::UploadedFile.new(
      Rails.root.join("spec/fixtures/files/voice_note.mp3"), "audio/mpeg"
    )
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  describe "posting a voice note in an open room" do
    it "persists the message as :pending and enqueues the transcode on the default queue" do
      sign_in(member)

      expect {
        post channel_room_messages_path(channel, open_room),
             params: { message: { voice_note: voice_upload } }, as: :turbo_stream
      }.to change(Message, :count).by(1)
        .and have_enqueued_job(TranscodeVoiceNoteJob).on_queue("default")

      message = Message.last
      expect(message.voice_note).to be_attached
      expect(message.voice_note_pending?).to be(true)
    end
  end

  describe "posting a voice note where the member cannot write" do
    it "rejects it in a locked room: no message, no transcode enqueued" do
      sign_in(member)

      expect {
        post channel_room_messages_path(channel, locked_room),
             params: { message: { voice_note: voice_upload } }
      }.not_to change(Message, :count)

      expect(response).to have_http_status(:redirect)
      expect(TranscodeVoiceNoteJob).not_to have_been_enqueued
    end
  end
end
