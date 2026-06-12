# frozen_string_literal: true

require "swagger_helper"

# Contract spec (rswag) for GET /api/v1/me. Documents the account projection, the
# Bearer-auth 401, the rate-limit 429, and the X-RateLimit-* response headers that
# ride on every authenticated response (documented here once, as shared plumbing).
# run_test! issues a real request and validates the body against the declared schema,
# so this doc cannot drift from the serializer.
RSpec.describe "Account", type: :request do
  let(:account) { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }

  def bearer_for(account, scopes: [ "read" ])
    _token, raw = issue_token(account: account, scopes: scopes)
    "Bearer #{raw}"
  end

  path "/api/v1/me" do
    get "Current account" do
      tags "Account"
      description "Returns the account that owns the Bearer token."
      produces "application/json"
      security [ { bearer_auth: [] } ]

      response "200", "authenticated owner account" do
        schema "$ref" => "#/components/schemas/AccountEnvelope"
        header "X-RateLimit-Limit",     schema: { type: :integer }, description: "Per-minute budget for this token (300 reads / 60 writes)."
        header "X-RateLimit-Remaining", schema: { type: :integer }, description: "Requests left in the current window."
        header "X-RateLimit-Reset",     schema: { type: :integer }, description: "Unix epoch (seconds) when the window resets."

        let(:Authorization) { bearer_for(account) }

        run_test! do |response|
          expect(JSON.parse(response.body).dig("data", "account_name")).to eq("alice")
        end
      end

      response "401", "missing or invalid token (neutral envelope)" do
        schema "$ref" => "#/components/schemas/Error"
        let(:Authorization) { nil }
        run_test!
      end

      response "429", "per-token rate limit exceeded" do
        schema "$ref" => "#/components/schemas/Error"
        header "Retry-After", schema: { type: :integer }, description: "Seconds to wait before retrying."

        let(:Authorization) { bearer_for(account) }
        before { stub_const("Api::RateLimiting::READ_LIMIT", 0) }

        run_test!
      end
    end
  end
end
