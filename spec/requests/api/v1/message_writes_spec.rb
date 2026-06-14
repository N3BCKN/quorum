require "rails_helper"

# Write API for room messages (POST /api/v1/rooms/:room_id/messages). The central
# claim of this slice: an API message travels the EXACT SAME CreateRoomMessage
# pipeline as the UI composer — so it broadcasts, fans out unread, resolves mentions,
# and obeys post_policy / @everyone gating identically. Also proves the "write" scope
# gate and that markdown is stored raw (XSS neutralized only at render).
RSpec.describe "API V1 message writes", type: :request do
  include ActiveJob::TestHelper

  let(:poster) { Account.create!(account_name: "poster", email: "poster@example.com", password: "password123") }
  let(:other)  { Account.create!(account_name: "other",  email: "other@example.com",  password: "password123") }

  let(:channel) { Channel.create!(name: "General", owner: poster) }
  let!(:poster_membership) { channel.memberships.create!(account: poster, display_name: "Poster", role: :admin) }
  let!(:other_membership)  { channel.memberships.create!(account: other,  display_name: "Other",  role: :member) }
  let(:room) { channel.rooms.create!(name: "Open") } # default post_policy: :everyone

  def issue_token(account: poster, scopes: [ "write" ])
    token, raw = ApiToken.issue(account: account, name: "test", scopes: scopes)
    token.save!
    raw
  end

  def bearer(raw) = { "Authorization" => "Bearer #{raw}" }
  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")

  def post_message(raw, body:, room_id: room.id, parent_message_id: nil)
    payload = { body: body }
    payload[:parent_message_id] = parent_message_id unless parent_message_id.nil?
    post "/api/v1/rooms/#{room_id}/messages",
         headers: bearer(raw), params: { message: payload }, as: :json
  end

  # A persisted root message in `room` to reply to (validations bypassed for setup speed).
  def seed_root(in_room: room, by: poster, body: "root", deleted: false)
    root = in_room.messages.new(author: by, body: body)
    root.save!(validate: false)
    root.update_columns(deleted_at: Time.current) if deleted
    root
  end

  describe "scope + happy path" do
    it "creates a message and returns the serialized row (write token)" do
      raw = issue_token

      expect { post_message(raw, body: "hello") }.to change(Message, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json.dig("data", "body")).to eq("hello")
      expect(json.dig("data", "author", "id")).to eq(poster.id)
      expect(json.dig("data", "author", "display_name")).to eq("Poster")
    end

    it "rejects a read-only token with 403 and creates nothing" do
      raw = issue_token(scopes: [ "read" ])

      expect { post_message(raw, body: "nope") }.not_to change(Message, :count)

      expect(response).to have_http_status(:forbidden)
      expect(error_code).to eq("forbidden")
    end
  end

  describe "shared pipeline parity with the UI" do
    it "broadcasts, fans out unread, and persists individual mentions (same as the composer)" do
      raw = issue_token

      expect { post_message(raw, body: "hi @other") }
        .to have_enqueued_job(BroadcastRoomMessageJob)
        .and have_enqueued_job(FanOutUnreadJob)

      expect(Message.last.mentions.pluck(:account_id)).to eq([ other.id ])
    end
  end

  describe "post_policy is enforced through the API (MessagePolicy#create?)" do
    it "lets channel leadership post to a restricted room" do
      restricted = channel.rooms.create!(name: "Announce", post_policy: :restricted)
      raw = issue_token(account: poster) # owner/admin → leads channel

      expect { post_message(raw, body: "notice", room_id: restricted.id) }.to change(Message, :count).by(1)
      expect(response).to have_http_status(:created)
    end

    it "rejects a plain member posting to a restricted room (403, nothing created)" do
      restricted = channel.rooms.create!(name: "Announce", post_policy: :restricted)
      raw = issue_token(account: other) # plain member

      expect { post_message(raw, body: "x", room_id: restricted.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it "rejects everyone in a locked room (403)" do
      locked = channel.rooms.create!(name: "Closed", post_policy: :locked)
      raw = issue_token(account: poster)

      expect { post_message(raw, body: "x", room_id: locked.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
    end

    it "rejects a non-member of the room's channel (403)" do
      secret      = Channel.create!(name: "Secret", owner: other, visibility: :private)
      secret_room = secret.rooms.create!(name: "Hidden")
      raw = issue_token(account: poster) # not a member of `secret`

      expect { post_message(raw, body: "x", room_id: secret_room.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "@everyone is gated by rank (RoomPolicy#mention_everyone?)" do
    it "silently downgrades a plain member's @everyone (no channel scope)" do
      raw = issue_token(account: other) # member

      post_message(raw, body: "@everyone hello")

      expect(response).to have_http_status(:created)
      expect(Message.last.mention_scope).not_to eq("channel")
    end

    it "resolves a leader's @everyone to channel scope" do
      raw = issue_token(account: poster) # leads channel

      post_message(raw, body: "@everyone hello")

      expect(Message.last.mention_scope).to eq("channel")
    end
  end

  describe "thread replies via parent_message_id (THREADS-API)" do
    it "creates a reply through the shared pipeline (bumps the root, thread broadcast, no main unread)" do
      raw  = issue_token
      root = seed_root

      expect { post_message(raw, body: "a reply", parent_message_id: root.id) }
        .to change(Message, :count).by(1)
        .and have_enqueued_job(BroadcastThreadReplyJob)

      expect(response).to have_http_status(:created)
      expect(json.dig("data", "parent_message_id")).to eq(root.id)
      expect(json.dig("data", "reply_count")).to eq(0)
      expect(root.reload.replies_count).to eq(1)
    end

    it "does NOT fan out the main-room unread for a reply (threads carry their own signal)" do
      raw  = issue_token
      root = seed_root

      expect { post_message(raw, body: "a reply", parent_message_id: root.id) }
        .not_to have_enqueued_job(FanOutUnreadJob)
    end

    it "rejects a reply-to-a-reply with a neutral 404 (single-level)" do
      raw   = issue_token
      root  = seed_root
      reply = root.replies.new(author: poster, body: "child", messageable: room)
      reply.save!(validate: false)

      expect { post_message(raw, body: "nested", parent_message_id: reply.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
    end

    it "rejects a parent in another room with a neutral 404" do
      raw          = issue_token
      other_room   = channel.rooms.create!(name: "Other")
      foreign_root = seed_root(in_room: other_room)

      expect { post_message(raw, body: "x", parent_message_id: foreign_root.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:not_found)
    end

    it "rejects a non-existent parent with a neutral 404" do
      raw = issue_token

      expect { post_message(raw, body: "x", parent_message_id: 999_999) }.not_to change(Message, :count)
      expect(response).to have_http_status(:not_found)
    end

    it "rejects a reply to a soft-deleted root with a 422 (informative)" do
      raw  = issue_token
      root = seed_root(deleted: true)

      expect { post_message(raw, body: "x", parent_message_id: root.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(error_code).to eq("validation_failed")
    end

    it "still enforces post_policy on the reply path (locked room → 403)" do
      raw    = issue_token
      locked = channel.rooms.create!(name: "Closed", post_policy: :locked)
      root   = seed_root(in_room: locked)

      expect { post_message(raw, body: "x", room_id: locked.id, parent_message_id: root.id) }.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "markdown / XSS" do
    it "stores the body raw and neutralizes script at render time" do
      raw = issue_token

      post_message(raw, body: "<script>alert(1)</script>")

      message = Message.last
      expect(message.body).to eq("<script>alert(1)</script>") # persisted verbatim
      expect(MessageFormatter.render(message.body)).not_to include("<script>")
    end
  end

  describe "validation" do
    it "returns 422 with field/code details for a blank body" do
      raw = issue_token

      expect { post_message(raw, body: "") }.not_to change(Message, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(error_code).to eq("validation_failed")
      expect(json.dig("error", "details").map { |d| d["field"] }).to include("base")
    end
  end
end
