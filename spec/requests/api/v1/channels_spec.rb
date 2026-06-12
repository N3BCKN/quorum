require "rails_helper"

# Read API for channels and their rooms. Proves the access boundary (ChannelPolicy /
# RoomPolicy reused verbatim), the anti-enumeration neutral 404, and the cursor contract.
RSpec.describe "API V1 channels", type: :request do
  let(:account) { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:other)   { Account.create!(account_name: "stranger", email: "stranger@example.com", password: "password123") }

  def issue_token(scopes: [ "read" ], **opts)
    token, raw = ApiToken.issue(account: account, name: "test", scopes: scopes, **opts)
    token.save!
    [ token, raw ]
  end

  def bearer(raw) = { "Authorization" => "Bearer #{raw}" }
  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")
  def data_ids = json.fetch("data").map { |h| h["id"] }

  # Build a channel the token account belongs to (member of), so private ones are visible.
  def member_channel(name:, visibility: :public, role: :member)
    channel = Channel.create!(name: name, owner: account, visibility: visibility)
    channel.memberships.create!(account: account, display_name: "Me", role: role)
    channel
  end

  describe "GET /api/v1/channels (index)" do
    it "lists public + member-private channels, excluding non-member-private and archived" do
      public_chan  = Channel.create!(name: "Public", owner: other)            # visible to all
      member_priv  = member_channel(name: "MinePriv", visibility: :private)   # visible (member)
      Channel.create!(name: "Secret", owner: other, visibility: :private)     # hidden (non-member)
      Channel.create!(name: "Old", owner: other).update!(archived_at: Time.current) # hidden (archived)

      _token, raw = issue_token
      get "/api/v1/channels", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(data_ids).to contain_exactly(public_chan.id, member_priv.id)
    end

    it "paginates with an opaque cursor and ends with next_cursor null" do
      ids = Array.new(5) { |i| Channel.create!(name: "C#{i}", owner: other).id }.sort
      _token, raw = issue_token

      collected = []
      cursor = nil
      loop do
        params = { limit: 2 }
        params[:cursor] = cursor if cursor
        get "/api/v1/channels", headers: bearer(raw), params: params
        expect(response).to have_http_status(:ok)
        collected.concat(data_ids)
        cursor = json["next_cursor"]
        break if cursor.nil?
      end

      expect(collected).to eq(ids)            # every channel, once, in keyset order
      expect(json["next_cursor"]).to be_nil   # null at the end
    end

    it "clamps limit to the hard max" do
      Array.new(3) { |i| Channel.create!(name: "C#{i}", owner: other) }
      _token, raw = issue_token

      get "/api/v1/channels", headers: bearer(raw), params: { limit: 9999 }

      expect(response).to have_http_status(:ok)
      expect(json["data"].size).to be <= Api::CursorPagination::MAX_LIMIT
    end

    it "rejects a malformed cursor with 400 bad_request" do
      _token, raw = issue_token
      get "/api/v1/channels", headers: bearer(raw), params: { cursor: "!!!garbage!!!" }

      expect(response).to have_http_status(:bad_request)
      expect(error_code).to eq("bad_request")
    end

    it "exposes only the whitelisted fields" do
      Channel.create!(name: "Public", owner: other)
      _token, raw = issue_token

      get "/api/v1/channels", headers: bearer(raw)

      expect(json.fetch("data").first.keys).to contain_exactly(
        "id", "name", "slug", "visibility", "description", "members_count"
      )
    end

    it "issues a constant number of queries regardless of page size (no per-channel count)" do
      Array.new(8) { |i| Channel.create!(name: "C#{i}", owner: other) }
      _token, raw = issue_token
      get "/api/v1/channels", headers: bearer(raw), params: { limit: 1 } # warm last_used_at

      small = count_queries { get "/api/v1/channels", headers: bearer(raw), params: { limit: 2 } }
      large = count_queries { get "/api/v1/channels", headers: bearer(raw), params: { limit: 8 } }

      expect(large).to eq(small)
    end
  end

  describe "GET /api/v1/channels/:id (show)" do
    it "returns an accessible channel" do
      channel = Channel.create!(name: "Public", owner: other)
      _token, raw = issue_token

      get "/api/v1/channels/#{channel.id}", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(json.fetch("data")["id"]).to eq(channel.id)
    end

    it "returns a neutral 404 for a private channel the account is not in" do
      channel = Channel.create!(name: "Secret", owner: other, visibility: :private)
      _token, raw = issue_token

      get "/api/v1/channels/#{channel.id}", headers: bearer(raw)
      private_body = response.body

      # Byte-identical to a genuinely missing id — no enumeration oracle.
      get "/api/v1/channels/999999", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
      expect(private_body).to eq(response.body)
    end
  end

  describe "GET /api/v1/channels/:id/rooms" do
    it "lists rooms the member can enter, gated by min_role, with next_cursor null" do
      channel = member_channel(name: "General", role: :member)
      open_room = channel.rooms.create!(name: "Open")
      channel.rooms.create!(name: "Mods", min_role: :moderator) # member can't enter
      _token, raw = issue_token

      get "/api/v1/channels/#{channel.id}/rooms", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(data_ids).to eq([ open_room.id ])
      expect(json["next_cursor"]).to be_nil
    end

    it "returns a neutral 404 for a private channel the account is not in" do
      channel = Channel.create!(name: "Secret", owner: other, visibility: :private)
      channel.rooms.create!(name: "Open")
      _token, raw = issue_token

      get "/api/v1/channels/#{channel.id}/rooms", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
    end

    it "returns an empty list for a public channel the account has not joined" do
      channel = Channel.create!(name: "Public", owner: other)
      channel.rooms.create!(name: "Open")
      _token, raw = issue_token

      get "/api/v1/channels/#{channel.id}/rooms", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      expect(json.fetch("data")).to eq([])
    end
  end

  describe "scope" do
    # The require_scope before_action is shared plumbing exercised in me_spec; here we
    # just confirm a read-scoped token reaches the resource (read is the minimum a GET
    # needs; write implies read).
    it "lets a read token list channels" do
      _token, raw = issue_token(scopes: [ "read" ])
      get "/api/v1/channels", headers: bearer(raw)
      expect(response).to have_http_status(:ok)
    end
  end

  # Counts AR SELECT/INSERT/UPDATE queries (ignoring SCHEMA/TRANSACTION noise) during block.
  def count_queries
    count = 0
    counter = lambda do |_name, _start, _finish, _id, payload|
      count += 1 unless payload[:name].to_s =~ /SCHEMA|TRANSACTION/
    end
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end
end
