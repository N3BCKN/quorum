# frozen_string_literal: true

require "swagger_helper"

# Contract spec (rswag) for the Channels read API: list (with cursor pagination), show,
# and nested rooms. Documents the list envelope + next_cursor, the limit/cursor query
# params, the neutral 404 for an inaccessible private channel, and the 400 on a
# malformed cursor.
RSpec.describe "Channels", type: :request do
  let(:account) { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }
  let(:owner)   { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }

  def bearer_for(account, scopes: [ "read" ])
    _token, raw = issue_token(account: account, scopes: scopes)
    "Bearer #{raw}"
  end

  # A channel the token owner belongs to, so its rooms (and private visibility) resolve.
  def member_channel(visibility: :public, role: :member)
    channel = Channel.create!(name: "General", owner: account, visibility: visibility)
    channel.memberships.create!(account: account, display_name: "Alice", role: role)
    channel
  end

  path "/api/v1/channels" do
    get "List channels" do
      tags "Channels"
      description "Public channels plus private channels the token owner is a member of. Keyset-paginated by id."
      produces "application/json"
      security [ { bearer_auth: [] } ]
      parameter name: :limit,  in: :query, required: false, schema: { type: :integer, minimum: 1, maximum: 200, default: 50 },
                description: "Page size (clamped to 1..200, default 50)."
      parameter name: :cursor, in: :query, required: false, schema: { type: :string },
                description: "Opaque cursor from the previous page's next_cursor."

      response "200", "a page of channels" do
        schema "$ref" => "#/components/schemas/ChannelListEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:limit)  { 50 }
        let(:cursor) { nil }
        before { Channel.create!(name: "Public", owner: owner) }

        run_test! do |response|
          expect(JSON.parse(response.body)).to have_key("next_cursor")
        end
      end

      response "400", "malformed cursor" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:limit)  { nil }
        let(:cursor) { "!!!garbage!!!" }
        run_test!
      end
    end
  end

  path "/api/v1/channels/{id}" do
    parameter name: :id, in: :path, schema: { type: :integer }

    get "Show a channel" do
      tags "Channels"
      description "A channel the token owner can see. An inaccessible private channel returns a neutral 404."
      produces "application/json"
      security [ { bearer_auth: [] } ]

      response "200", "the channel" do
        schema "$ref" => "#/components/schemas/ChannelEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:id) { Channel.create!(name: "Public", owner: owner).id }
        run_test!
      end

      response "404", "not found, or private and not a member (neutral)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:id) { Channel.create!(name: "Secret", owner: owner, visibility: :private).id }
        run_test!
      end
    end
  end

  path "/api/v1/channels/{id}/rooms" do
    parameter name: :id, in: :path, schema: { type: :integer }

    get "List a channel's rooms" do
      tags "Channels"
      description "Rooms the token owner may enter (gated by min_role). Bounded set — next_cursor is always null."
      produces "application/json"
      security [ { bearer_auth: [] } ]

      response "200", "the channel's accessible rooms" do
        schema "$ref" => "#/components/schemas/RoomListEnvelope"
        let(:Authorization) { bearer_for(account) }
        let(:id) do
          channel = member_channel
          channel.rooms.create!(name: "Open")
          channel.id
        end
        run_test! do |response|
          expect(JSON.parse(response.body)["next_cursor"]).to be_nil
        end
      end

      response "404", "private channel the token owner is not in (neutral)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { bearer_for(account) }
        let(:id) { Channel.create!(name: "Secret", owner: owner, visibility: :private).id }
        run_test!
      end
    end
  end
end
