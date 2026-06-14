# frozen_string_literal: true

require "swagger_helper"

# Contract spec (rswag) for Messages: room history (cursor-paginated, newest-first),
# single message, and posting a message. Documents the message projection (raw Markdown
# body + minimal author with per-channel display_name), the write-scope 403, and the
# validation 422.
RSpec.describe "Messages", type: :request do
  let(:account) { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }

  # A channel the token owner administers, with one open room — enough to read history
  # and to post (post_policy defaults to :everyone).
  let(:channel) { Channel.create!(name: "General", owner: account) }
  let!(:membership) { channel.memberships.create!(account: account, display_name: "Alice (Dev)", role: :admin) }
  let(:room) { channel.rooms.create!(name: "Open") }

  def bearer_for(account, scopes: [ "read" ])
    _token, raw = issue_token(account: account, scopes: scopes)
    "Bearer #{raw}"
  end

  def seed_message(body: "hello")
    message = room.messages.new(author: account, body: body)
    message.save!(validate: false)
    message
  end

  path "/api/v1/rooms/{room_id}/messages" do
    parameter name: :room_id, in: :path, schema: { type: :integer }

    get "List a room's messages" do
      tags "Messages"
      description "Newest-first keyset page over the room's (non-deleted) messages. By default " \
                  "only main-stream messages (thread roots) are returned; soft-deleted messages " \
                  "are omitted."
      produces "application/json"
      security [ { bearer_auth: [] } ]
      parameter name: :limit,  in: :query, required: false, schema: { type: :integer, minimum: 1, maximum: 200, default: 50 },
                description: "Page size (clamped to 1..200, default 50)."
      parameter name: :cursor, in: :query, required: false, schema: { type: :string },
                description: "Opaque cursor from the previous page's next_cursor."
      parameter name: :include_thread_replies, in: :query, required: false,
                schema: { type: :boolean, default: false },
                description: "When true, the page also includes thread replies (a flat stream of " \
                             "roots + replies). Default false returns only main-stream messages."

      response "200", "a page of messages" do
        schema "$ref" => "#/components/schemas/MessageListEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:room_id) { room.id }
        let(:limit)   { 50 }
        let(:cursor)  { nil }
        let(:include_thread_replies) { nil }
        before { seed_message }

        run_test! do |response|
          expect(JSON.parse(response.body).dig("data", 0, "author", "display_name")).to eq("Alice (Dev)")
        end
      end

      response "404", "room not found or not accessible (neutral)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:room_id) { 999_999 }
        let(:limit)   { nil }
        let(:cursor)  { nil }
        let(:include_thread_replies) { nil }
        run_test!
      end
    end

    post "Post a message" do
      tags "Messages"
      description "Creates a message as the token owner through the same pipeline as the web " \
                  "composer. Requires the write scope. Pass an optional parent_message_id (a ROOT " \
                  "message's id in this room) to post a thread reply instead of a main-stream message."
      consumes "application/json"
      produces "application/json"
      security [ { bearer_auth: [] } ]
      parameter name: :message, in: :body, schema: { "$ref" => "#/components/schemas/MessageInput" }

      response "201", "the created message" do
        schema "$ref" => "#/components/schemas/MessageEnvelope"
        let(:Authorization) { bearer_for(account, scopes: [ "write" ]) }
        let(:room_id) { room.id }
        let(:message) { { message: { body: "hello world" } } }
        run_test! do |response|
          expect(JSON.parse(response.body).dig("data", "body")).to eq("hello world")
        end
      end

      response "201", "the created thread reply (parent_message_id set)" do
        schema "$ref" => "#/components/schemas/MessageEnvelope"
        let(:Authorization) { bearer_for(account, scopes: [ "write" ]) }
        let(:room_id) { room.id }
        let(:root)    { seed_message(body: "root") }
        let(:message) { { message: { body: "a reply", parent_message_id: root.id } } }
        run_test! do |response|
          body = JSON.parse(response.body)
          expect(body.dig("data", "parent_message_id")).to eq(root.id)
          expect(body.dig("data", "reply_count")).to eq(0)
        end
      end

      response "403", "read-only token (missing write scope)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account, scopes: [ "read" ]) }
        let(:room_id) { room.id }
        let(:message) { { message: { body: "nope" } } }
        run_test!
      end

      response "422", "validation failed (e.g. blank body)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account, scopes: [ "write" ]) }
        let(:room_id) { room.id }
        let(:message) { { message: { body: "" } } }
        run_test!
      end
    end
  end

  path "/api/v1/messages/{id}" do
    parameter name: :id, in: :path, schema: { type: :integer }

    get "Show a message" do
      tags "Messages"
      description "One message the token owner can access. An inaccessible, deleted, or missing message is a neutral 404."
      produces "application/json"
      security [ { bearer_auth: [] } ]

      response "200", "the message" do
        schema "$ref" => "#/components/schemas/MessageEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:id) { seed_message.id }
        run_test!
      end

      response "404", "not found or not accessible (neutral)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:id) { 999_999 }
        run_test!
      end
    end
  end

  path "/api/v1/messages/{id}/replies" do
    parameter name: :id, in: :path, schema: { type: :integer },
              description: "A ROOT message's id. A reply id, or an inaccessible/deleted/missing " \
                           "message, is a neutral 404."

    get "List a message's thread replies" do
      tags "Messages"
      description "Newest-first keyset page over a root message's thread replies (soft-deleted " \
                  "replies omitted). The id must be a root; anything else is a neutral 404."
      produces "application/json"
      security [ { bearer_auth: [] } ]
      parameter name: :limit,  in: :query, required: false, schema: { type: :integer, minimum: 1, maximum: 200, default: 50 },
                description: "Page size (clamped to 1..200, default 50)."
      parameter name: :cursor, in: :query, required: false, schema: { type: :string },
                description: "Opaque cursor from the previous page's next_cursor."

      response "200", "a page of replies" do
        schema "$ref" => "#/components/schemas/MessageListEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:root)   { seed_message(body: "root") }
        let(:id)     { root.id }
        let(:limit)  { 50 }
        let(:cursor) { nil }
        before do
          reply = room.messages.new(author: account, body: "a reply", parent_message: root)
          reply.save!(validate: false)
        end

        run_test! do |response|
          body = JSON.parse(response.body)
          expect(body.dig("data", 0, "parent_message_id")).to eq(root.id)
        end
      end

      response "404", "not a root, inaccessible, or missing (neutral)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:id)     { 999_999 }
        let(:limit)  { nil }
        let(:cursor) { nil }
        run_test!
      end
    end
  end
end
