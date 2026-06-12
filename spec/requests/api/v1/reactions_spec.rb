require "rails_helper"

# Write API for reactions: POST adds, DELETE removes (explicit verbs, not the UI's
# toggle). Proves the "write" scope gate, the emoji allowlist + per-account cap,
# MessagePolicy#react? parity (locked room is read-only), idempotency (no duplicate /
# no re-broadcast), and that each real change enqueues BroadcastReactionJob.
RSpec.describe "API V1 reactions", type: :request do
  include ActiveJob::TestHelper

  let(:poster) { Account.create!(account_name: "poster", email: "poster@example.com", password: "password123") }
  let(:other)  { Account.create!(account_name: "other",  email: "other@example.com",  password: "password123") }

  let(:channel) { Channel.create!(name: "General", owner: poster) }
  let!(:poster_membership) { channel.memberships.create!(account: poster, display_name: "Poster", role: :admin) }
  let!(:other_membership)  { channel.memberships.create!(account: other,  display_name: "Other",  role: :member) }
  let(:room) { channel.rooms.create!(name: "Open") } # default post_policy: :everyone

  let(:message) do
    m = room.messages.new(author: poster, body: "react to me")
    m.save!(validate: false)
    m
  end

  def issue_token(account: other, scopes: [ "write" ])
    token, raw = ApiToken.issue(account: account, name: "test", scopes: scopes)
    token.save!
    raw
  end

  def bearer(raw) = { "Authorization" => "Bearer #{raw}" }
  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")

  def post_reaction(raw, emoji, message_id: message.id)
    post "/api/v1/messages/#{message_id}/reactions", headers: bearer(raw), params: { emoji: emoji }, as: :json
  end

  def delete_reaction(raw, emoji, message_id: message.id)
    delete "/api/v1/messages/#{message_id}/reactions/#{ERB::Util.url_encode(emoji)}", headers: bearer(raw), as: :json
  end

  describe "POST .../reactions" do
    it "adds an allowlisted emoji (201, serialized) and broadcasts" do
      raw = issue_token

      expect { post_reaction(raw, "👍") }
        .to change(Reaction, :count).by(1)
        .and have_enqueued_job(BroadcastReactionJob)

      expect(response).to have_http_status(:created)
      expect(json.dig("data", "emoji")).to eq("👍")
      expect(json.dig("data", "message_id")).to eq(message.id)
      expect(json.dig("data", "account_id")).to eq(other.id)
    end

    it "is idempotent: a repeat POST neither duplicates nor re-broadcasts" do
      raw = issue_token
      post_reaction(raw, "👍")

      expect { post_reaction(raw, "👍") }.not_to change(Reaction, :count)
      expect(response).to have_http_status(:created)

      expect { post_reaction(raw, "👍") }.not_to have_enqueued_job(BroadcastReactionJob)
    end

    it "rejects a non-allowlisted emoji with 422" do
      raw = issue_token

      expect { post_reaction(raw, "🦄") }.not_to change(Reaction, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(error_code).to eq("validation_failed")
      expect(json.dig("error", "details").map { |d| d["field"] }).to include("emoji")
    end

    it "rejects a read-only token with 403" do
      raw = issue_token(scopes: [ "read" ])

      expect { post_reaction(raw, "👍") }.not_to change(Reaction, :count)

      expect(response).to have_http_status(:forbidden)
      expect(error_code).to eq("forbidden")
    end

    it "rejects reacting in a locked room (MessagePolicy#react? → engage?) with 403" do
      locked      = channel.rooms.create!(name: "Closed", post_policy: :locked)
      locked_msg  = locked.messages.new(author: poster, body: "frozen")
      locked_msg.save!(validate: false)
      raw = issue_token

      expect { post_reaction(raw, "👍", message_id: locked_msg.id) }.not_to change(Reaction, :count)

      expect(response).to have_http_status(:forbidden)
    end

    it "rejects reacting to a soft-deleted message with 422" do
      message.update_columns(deleted_at: Time.current)
      raw = issue_token

      post_reaction(raw, "👍")

      expect(response).to have_http_status(:unprocessable_entity)
      expect(error_code).to eq("unprocessable_entity")
    end

    it "returns a neutral 404 (not 403) for a message the token owner cannot access" do
      secret      = Channel.create!(name: "Secret", owner: poster, visibility: :private)
      secret_room = secret.rooms.create!(name: "Hidden") # `other` is NOT a member of `secret`
      hidden      = secret_room.messages.new(author: poster, body: "secret")
      hidden.save!(validate: false)
      raw = issue_token # `other`

      post_reaction(raw, "👍", message_id: hidden.id)
      inaccessible_body = response.body
      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")

      # Indistinguishable from a missing id: same status AND same body (no existence oracle).
      post_reaction(raw, "👍", message_id: 999_999)
      expect(response).to have_http_status(:not_found)
      expect(inaccessible_body).to eq(response.body)
    end
  end

  describe "DELETE .../reactions/:emoji" do
    it "removes the reaction (204) and broadcasts" do
      raw = issue_token
      post_reaction(raw, "👍")

      expect { delete_reaction(raw, "👍") }
        .to change(Reaction, :count).by(-1)
        .and have_enqueued_job(BroadcastReactionJob)

      expect(response).to have_http_status(:no_content)
    end

    it "is an idempotent no-op when the reaction is absent (204, no broadcast)" do
      raw = issue_token

      expect { delete_reaction(raw, "👍") }.not_to have_enqueued_job(BroadcastReactionJob)

      expect(response).to have_http_status(:no_content)
    end

    it "is a 204 no-op on a soft-deleted message without destroying or broadcasting" do
      raw = issue_token
      post_reaction(raw, "👍")
      message.update_columns(deleted_at: Time.current)

      expect { delete_reaction(raw, "👍") }.not_to have_enqueued_job(BroadcastReactionJob)

      expect(response).to have_http_status(:no_content)
      expect(Reaction.where(message_id: message.id).count).to eq(1) # tombstone guard: not removed
    end
  end

  describe "per-message reaction throttle (30/min, on top of the global write bucket)" do
    it "429s after 30 reaction actions on a single message within the window" do
      raw = issue_token

      # Alternate POST/DELETE of the same emoji: each is a real state change (a broadcast),
      # exactly the single-stream amplification the per-message limit must bound.
      30.times do |i|
        i.even? ? post_reaction(raw, "👍") : delete_reaction(raw, "👍")
        expect(response.status).to be_in([ 201, 204 ])
      end

      post_reaction(raw, "👍")
      expect(response).to have_http_status(:too_many_requests)
      expect(error_code).to eq("rate_limited")
      expect(response.headers["Retry-After"]).to be_present
    end
  end
end
