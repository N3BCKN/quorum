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

  def post_message(raw, body:, room_id: room.id)
    post "/api/v1/rooms/#{room_id}/messages",
         headers: bearer(raw), params: { message: { body: body } }, as: :json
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
