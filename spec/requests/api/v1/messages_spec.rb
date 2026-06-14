require "rails_helper"

# Read API for room messages and single messages. Proves: kept-only (no tombstones),
# the desc keyset cursor, the RoomPolicy/searchable_by access boundary (neutral 404),
# the minimal author projection with a per-channel display_name, and zero N+1.
RSpec.describe "API V1 messages", type: :request do
  let(:account) { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }

  let(:channel) { Channel.create!(name: "General", owner: account) }
  let!(:my_membership)     { channel.memberships.create!(account: account, display_name: "Me", role: :admin) }
  let!(:author_membership) { channel.memberships.create!(account: author, display_name: "Alice (Dev)", role: :member) }
  let(:room) { channel.rooms.create!(name: "Open") }

  def issue_token(scopes: [ "read" ], **opts)
    token, raw = ApiToken.issue(account: account, name: "test", scopes: scopes, **opts)
    token.save!
    [ token, raw ]
  end

  def bearer(raw) = { "Authorization" => "Bearer #{raw}" }
  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")
  def data_ids = json.fetch("data").map { |h| h["id"] }

  # Persist a message at a deterministic created_at so the keyset order is stable.
  def create_message(in_room: room, by: author, body: "hi", at: nil, deleted: false)
    message = in_room.messages.new(author: by, body: body)
    message.save!(validate: false)
    updates = {}
    updates[:created_at] = at if at
    updates[:deleted_at] = Time.current if deleted
    message.update_columns(updates) if updates.any?
    message
  end

  describe "GET /api/v1/rooms/:room_id/messages (index)" do
    it "excludes soft-deleted messages (no tombstones in the API)" do
      kept    = create_message(body: "alive")
      deleted = create_message(body: "gone", deleted: true)
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(data_ids).to eq([ kept.id ])
      expect(response.body).not_to include(deleted.id.to_s)
      expect(response.body).not_to include("gone")
    end

    it "excludes thread replies from the room timeline (THREADS-1)" do
      root  = create_message(body: "root")
      # Sentinel body so the content-leak guard below can't collide with serializer field
      # names (e.g. the additive reply_count key contains the substring "reply").
      reply = root.replies.new(author: author, body: "zzz-leak-canary", messageable: room)
      reply.save!(validate: false)
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(data_ids).to eq([ root.id ])
      expect(response.body).not_to include("zzz-leak-canary")
    end

    it "includes thread replies in a flat stream when include_thread_replies=true (THREADS-API)" do
      root  = create_message(body: "root")
      reply = root.replies.new(author: author, body: "a reply", messageable: room)
      reply.save!(validate: false)
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw), params: { include_thread_replies: true }

      expect(response).to have_http_status(:ok)
      expect(data_ids).to contain_exactly(root.id, reply.id)
    end

    it "exposes parent_message_id (null) and reply_count on root rows (THREADS-API)" do
      root = create_message(body: "root")
      root.update_columns(replies_count: 2)
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      row = json.fetch("data").first
      expect(row["parent_message_id"]).to be_nil
      expect(row["reply_count"]).to eq(2)
    end

    it "returns the minimal author projection with the per-channel display_name" do
      create_message(body: "hello")
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      author_json = json.fetch("data").first.fetch("author")
      expect(author_json).to eq(
        "id" => author.id, "account_name" => "alice", "display_name" => "Alice (Dev)"
      )
    end

    it "returns body as raw markdown" do
      create_message(body: "**bold** text")
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      expect(json.fetch("data").first["body"]).to eq("**bold** text")
      expect(response.body).not_to include("<strong>")
    end

    it "renders display_name null for an author who has left the channel" do
      create_message(body: "ghost")
      author_membership.destroy!
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      expect(json.fetch("data").first.dig("author", "display_name")).to be_nil
    end

    it "paginates newest-first with an opaque cursor, ending with next_cursor null" do
      base = Time.current.change(usec: 0)
      ids_oldest_first = Array.new(5) { |i| create_message(body: "m#{i}", at: base + i.seconds).id }
      expected_desc = ids_oldest_first.reverse
      _token, raw = issue_token

      collected = []
      cursor = nil
      loop do
        params = { limit: 2 }
        params[:cursor] = cursor if cursor
        get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw), params: params
        expect(response).to have_http_status(:ok)
        collected.concat(data_ids)
        cursor = json["next_cursor"]
        break if cursor.nil?
      end

      expect(collected).to eq(expected_desc) # strict created_at desc, no overlap/skip
      expect(json["next_cursor"]).to be_nil
    end

    it "rejects a malformed cursor with 400" do
      _token, raw = issue_token
      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw), params: { cursor: "nope" }
      expect(response).to have_http_status(:bad_request)
      expect(error_code).to eq("bad_request")
    end

    it "returns a neutral 404 when the account is not a member of the room's channel" do
      outsider_channel = Channel.create!(name: "Secret", owner: author, visibility: :private)
      outsider_room    = outsider_channel.rooms.create!(name: "Hidden")
      _token, raw = issue_token

      get "/api/v1/rooms/#{outsider_room.id}/messages", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
    end

    it "returns a neutral 404 when the member's rank is below the room's min_role" do
      my_membership.update!(role: :member)
      mod_room = channel.rooms.create!(name: "Mods", min_role: :moderator)
      _token, raw = issue_token

      get "/api/v1/rooms/#{mod_room.id}/messages", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
    end

    it "exposes only the whitelisted message keys" do
      create_message(body: "hi")
      _token, raw = issue_token

      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw)

      expect(json.fetch("data").first.keys).to contain_exactly(
        "id", "body", "author", "created_at", "edited_at", "parent_message_id", "reply_count"
      )
    end

    it "issues a constant number of queries regardless of page size or author count (no N+1)" do
      base = Time.current.change(usec: 0)
      15.times do |i|
        a = Account.create!(account_name: "u#{i}", email: "u#{i}@example.com", password: "password123")
        channel.memberships.create!(account: a, display_name: "U#{i}", role: :member)
        create_message(by: a, body: "m#{i}", at: base + i.seconds)
      end
      _token, raw = issue_token
      get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw), params: { limit: 1 } # warm last_used_at

      small = count_queries { get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw), params: { limit: 2 } }
      large = count_queries { get "/api/v1/rooms/#{room.id}/messages", headers: bearer(raw), params: { limit: 15 } }

      expect(large).to eq(small)  # author + display_name are batched; count does not scale
      expect(large).to be <= 10
    end
  end

  describe "GET /api/v1/messages/:id (show)" do
    it "returns an accessible room message with its display_name" do
      message = create_message(body: "single")
      _token, raw = issue_token

      get "/api/v1/messages/#{message.id}", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(json.fetch("data")["id"]).to eq(message.id)
      expect(json.fetch("data").dig("author", "display_name")).to eq("Alice (Dev)")
    end

    it "returns an accessible DM message with a null display_name (no per-channel identity)" do
      conversation = Conversation.create!(kind: :group)
      conversation.conversation_participants.create!(account: account)
      conversation.conversation_participants.create!(account: author)
      dm = conversation.messages.new(author: author, body: "dm hi")
      dm.save!(validate: false)
      _token, raw = issue_token

      get "/api/v1/messages/#{dm.id}", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(json.fetch("data").dig("author", "display_name")).to be_nil
    end

    it "returns a neutral 404 for a soft-deleted message even when the room is accessible" do
      message = create_message(body: "tombstoned", deleted: true)
      _token, raw = issue_token

      get "/api/v1/messages/#{message.id}", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
      expect(response.body).not_to include("tombstoned")
    end

    it "returns a neutral 404 for an inaccessible message (identical to a missing id)" do
      secret_channel = Channel.create!(name: "Secret", owner: author, visibility: :private)
      secret_room    = secret_channel.rooms.create!(name: "Hidden")
      message = create_message(in_room: secret_room, by: author, body: "secret")
      _token, raw = issue_token

      get "/api/v1/messages/#{message.id}", headers: bearer(raw)
      inaccessible_body = response.body

      get "/api/v1/messages/999999", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
      expect(inaccessible_body).to eq(response.body)
    end
  end

  describe "GET /api/v1/messages/:id/replies (thread)" do
    # Persist a reply at a deterministic created_at so the keyset order is stable.
    def create_reply(root:, by: author, body: "reply", at: nil, deleted: false)
      reply = root.replies.new(author: by, body: body, messageable: root.messageable)
      reply.save!(validate: false)
      updates = {}
      updates[:created_at] = at if at
      updates[:deleted_at] = Time.current if deleted
      reply.update_columns(updates) if updates.any?
      reply
    end

    it "returns a root's replies newest-first with a working cursor" do
      root = create_message(body: "root")
      base = Time.current.change(usec: 0)
      ids_oldest_first = Array.new(5) { |i| create_reply(root: root, body: "r#{i}", at: base + i.seconds).id }
      expected_desc = ids_oldest_first.reverse
      _token, raw = issue_token

      collected = []
      cursor = nil
      loop do
        params = { limit: 2 }
        params[:cursor] = cursor if cursor
        get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw), params: params
        expect(response).to have_http_status(:ok)
        collected.concat(data_ids)
        cursor = json["next_cursor"]
        break if cursor.nil?
      end

      expect(collected).to eq(expected_desc)
      expect(json["next_cursor"]).to be_nil
    end

    it "omits soft-deleted replies" do
      root = create_message(body: "root")
      kept    = create_reply(root: root, body: "alive")
      _deleted = create_reply(root: root, body: "gone", deleted: true)
      _token, raw = issue_token

      get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw)

      expect(data_ids).to eq([ kept.id ])
      expect(response.body).not_to include("gone")
    end

    it "returns an empty page for a root with no replies" do
      root = create_message(body: "root")
      _token, raw = issue_token

      get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(json.fetch("data")).to eq([])
      expect(json["next_cursor"]).to be_nil
    end

    it "returns a neutral 404 when :id is a reply, not a root (single-level)" do
      root  = create_message(body: "root")
      reply = create_reply(root: root, body: "child")
      _token, raw = issue_token

      get "/api/v1/messages/#{reply.id}/replies", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
    end

    it "returns a neutral 404 for an inaccessible root, identical to a missing id" do
      secret_channel = Channel.create!(name: "Secret", owner: author, visibility: :private)
      secret_room    = secret_channel.rooms.create!(name: "Hidden")
      hidden_root    = create_message(in_room: secret_room, by: author, body: "secret")
      create_reply(root: hidden_root, body: "secret reply")
      _token, raw = issue_token

      get "/api/v1/messages/#{hidden_root.id}/replies", headers: bearer(raw)
      inaccessible_body = response.body

      get "/api/v1/messages/999999/replies", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(inaccessible_body).to eq(response.body)
    end

    it "returns a neutral 404 for a soft-deleted root" do
      root = create_message(body: "root", deleted: true)
      _token, raw = issue_token

      get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
    end

    it "issues a constant number of queries regardless of reply/author count (no N+1)" do
      root = create_message(body: "root")
      base = Time.current.change(usec: 0)
      15.times do |i|
        a = Account.create!(account_name: "r#{i}", email: "r#{i}@example.com", password: "password123")
        channel.memberships.create!(account: a, display_name: "R#{i}", role: :member)
        create_reply(root: root, by: a, body: "r#{i}", at: base + i.seconds)
      end
      _token, raw = issue_token
      get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw), params: { limit: 1 } # warm last_used_at

      small = count_queries { get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw), params: { limit: 2 } }
      large = count_queries { get "/api/v1/messages/#{root.id}/replies", headers: bearer(raw), params: { limit: 15 } }

      expect(large).to eq(small)
      expect(large).to be <= 10
    end
  end

  def count_queries
    count = 0
    counter = lambda do |_name, _start, _finish, _id, payload|
      count += 1 unless payload[:name].to_s =~ /SCHEMA|TRANSACTION/
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end
end
