# frozen_string_literal: true

require "swagger_helper"

# Contract spec (rswag) for the Reactions write API: explicit POST (add) / DELETE
# (remove) verbs. Documents the reaction projection, the write-scope 403, the
# allowlist 422, and the idempotent 204 on delete.
RSpec.describe "Reactions", type: :request do
  let(:account) { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: account) }
  let!(:membership) { channel.memberships.create!(account: account, display_name: "Alice", role: :admin) }
  let(:room) { channel.rooms.create!(name: "Open") }
  let(:message) do
    m = room.messages.new(author: account, body: "react to me")
    m.save!(validate: false)
    m
  end

  def bearer_for(account, scopes: [ "write" ])
    _token, raw = issue_token(account: account, scopes: scopes)
    "Bearer #{raw}"
  end

  path "/api/v1/messages/{message_id}/reactions" do
    parameter name: :message_id, in: :path, schema: { type: :integer }

    post "Add a reaction" do
      tags "Reactions"
      description "Adds an allowlisted emoji as the token owner. Idempotent — a repeat POST is a no-op. Requires the write scope."
      consumes "application/json"
      produces "application/json"
      security [ { bearer_auth: [] } ]
      parameter name: :reaction, in: :body, schema: { "$ref" => "#/components/schemas/ReactionInput" }

      response "201", "the created (or already-present) reaction" do
        schema "$ref" => "#/components/schemas/ReactionEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:message_id) { message.id }
        let(:reaction) { { emoji: "👍" } }
        run_test! do |response|
          expect(JSON.parse(response.body).dig("data", "emoji")).to eq("👍")
        end
      end

      response "403", "read-only token (missing write scope)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account, scopes: [ "read" ]) }
        let(:message_id) { message.id }
        let(:reaction) { { emoji: "👍" } }
        run_test!
      end

      response "422", "emoji not allowlisted (or per-account cap exceeded)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:message_id) { message.id }
        let(:reaction) { { emoji: "🦄" } }
        run_test!
      end
    end
  end

  path "/api/v1/messages/{message_id}/reactions/{emoji}" do
    parameter name: :message_id, in: :path, schema: { type: :integer }
    parameter name: :emoji, in: :path, schema: { type: :string }, description: "URL-encoded emoji."

    delete "Remove a reaction" do
      tags "Reactions"
      description "Removes the token owner's reaction. Idempotent — removing an absent reaction still returns 204. Requires the write scope."
      produces "application/json"
      security [ { bearer_auth: [] } ]

      response "204", "removed (or already absent)" do
        let(:Authorization) { bearer_for(account) }
        let(:message_id) { message.id }
        let(:emoji) { ERB::Util.url_encode("👍") } # clients must URL-encode the emoji segment
        before { message.reactions.create!(account: account, emoji: "👍") }
        run_test!
      end

      response "403", "read-only token (missing write scope)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account, scopes: [ "read" ]) }
        let(:message_id) { message.id }
        let(:emoji) { ERB::Util.url_encode("👍") }
        run_test!
      end
    end
  end
end
