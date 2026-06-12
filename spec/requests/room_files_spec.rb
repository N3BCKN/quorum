require "rails_helper"

# "Files & resources" — the read-only library of a room's message attachments. It is
# a PROJECTION of the messages table (same access gate as RoomPolicy#show?), so the
# guarantees under test are: it surfaces this room's attachments newest-first, the
# type filter scopes correctly (audio stays out of "All"), soft-deleted messages'
# files never appear, each tile deep-links to its source message, an account without
# room access gets the neutral 404 (no file leak), and the listing query stays
# bounded as attachments grow (no N+1 across blobs — the main scalability risk).
RSpec.describe "Room files library", type: :request do
  let(:owner)    { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member)   { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:outsider) { Account.create!(account_name: "outsider", email: "outsider@example.com", password: "password123") }
  let(:channel)  { Channel.create!(name: "General", owner: owner) }
  let(:room)     { channel.rooms.create!(name: "Open") }

  def sign_in(account)
    post session_path, params: { email: account.email, password: "password123" }
  end

  # Attach a stored blob straight onto a saved message (bypassing the upload
  # allowlist on purpose) so the LIBRARY behaviour is proven independently of the
  # composer's validation.
  def message_with(name, content_type:, filename:, author: member)
    message = room.messages.create!(author: author, body: "see attached")
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: filename, content_type: content_type)
    ActiveStorage::Attachment.create!(name: name, record: message, blob: blob)
    message
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner,  display_name: "Owner",  role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  describe "GET /channels/:channel_id/rooms/:room_id/files" do
    it "lists the room's attachments, newest message first" do
      older = message_with("images", content_type: "image/png", filename: "old.png")
      older.update_column(:created_at, 2.hours.ago)
      message_with("documents", content_type: "application/pdf", filename: "new.pdf")
      sign_in(member)

      get channel_room_files_path(channel, room)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("old.png").and include("new.pdf")
      expect(response.body.index("new.pdf")).to be < response.body.index("old.png")
    end

    it "scopes by the type filter and keeps audio out of All" do
      message_with("images", content_type: "image/png", filename: "pic.png")
      message_with("documents", content_type: "application/pdf", filename: "doc.pdf")
      message_with("voice_note", content_type: "audio/mpeg", filename: "note.mp3")
      sign_in(member)

      get channel_room_files_path(channel, room) # default: All
      expect(response.body).to include("pic.png").and include("doc.pdf")
      expect(response.body).not_to include("note.mp3")

      get channel_room_files_path(channel, room, type: "images")
      expect(response.body).to include("pic.png")
      expect(response.body).not_to include("doc.pdf")

      get channel_room_files_path(channel, room, type: "audio")
      expect(response.body).to include("note.mp3")
      expect(response.body).not_to include("pic.png")
    end

    it "hides soft-deleted messages' attachments" do
      message_with("documents", content_type: "application/pdf", filename: "kept.pdf")
      gone = message_with("documents", content_type: "application/pdf", filename: "gone.pdf")
      gone.soft_delete!
      sign_in(member)

      get channel_room_files_path(channel, room)

      expect(response.body).to include("kept.pdf")
      expect(response.body).not_to include("gone.pdf")
    end

    it "deep-links each tile to its source message" do
      message = message_with("documents", content_type: "application/pdf", filename: "doc.pdf")
      sign_in(member)

      get channel_room_files_path(channel, room)

      expect(response.body).to include(channel_room_path(channel, room, message_id: message.id))
    end

    it "ignores a malformed cursor and serves the newest page (no 500)" do
      message_with("documents", content_type: "application/pdf", filename: "doc.pdf")
      sign_in(member)

      get channel_room_files_path(channel, room, before_time: "not-a-date", before_id: "abc")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("doc.pdf")
    end

    it "denies an account without room access the neutral 404 (no file leak)" do
      message_with("documents", content_type: "application/pdf", filename: "secret.pdf")
      sign_in(outsider)

      get channel_room_files_path(channel, room)

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include("secret.pdf")
    end
  end

  describe "RoomFilesPage query budget" do
    it "stays constant as attachments grow (no N+1 across blobs/attachments)" do
      3.times { |i| message_with("images", content_type: "image/png", filename: "a#{i}.png") }
      baseline = count_listing_queries
      7.times { |i| message_with("images", content_type: "image/png", filename: "b#{i}.png") }

      expect(count_listing_queries).to eq(baseline)
    end

    # Count the SQL the listing actually runs, then touch exactly what the tiles
    # touch (filename + blob content type per image) — proving the blobs are
    # eager-loaded, not fetched per tile.
    def count_listing_queries
      count = 0
      sub = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
      end
      page = RoomFilesPage.new(room: room).call
      page.messages.each { |m| m.images.each { |img| img.filename.to_s && img.blob.content_type } }
      count
    ensure
      ActiveSupport::Notifications.unsubscribe(sub)
    end
  end
end
