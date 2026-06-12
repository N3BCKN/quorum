require "rails_helper"

# Exercises the whole API skeleton through its first resource (GET /api/v1/me): Bearer
# auth, the neutral error envelope, scope enforcement and the rate limiter — proving the
# plumbing in Api::V1::BaseController works end-to-end.
RSpec.describe "API V1 /me", type: :request do
  let(:account) { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }

  # Persists a token (issue returns it unsaved) and hands back the raw secret, which only
  # exists at issue time.
  def issue_token(scopes: [ "read" ], **opts)
    token, raw = ApiToken.issue(account: account, name: "test", scopes: scopes, **opts)
    token.save!
    [ token, raw ]
  end

  def bearer(raw)
    { "Authorization" => "Bearer #{raw}" }
  end

  def error_code
    JSON.parse(response.body).dig("error", "code")
  end

  describe "authentication" do
    it "rejects a missing token with a neutral 401 envelope" do
      get "/api/v1/me"

      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq("unauthorized")
      expect(JSON.parse(response.body).dig("error", "message")).to be_present
    end

    it "rejects malformed Authorization headers with 401" do
      [ "Token abc", "Bearer not-a-qrm-token", "Bearer ", "Basic #{Base64.strict_encode64('a:b')}" ].each do |header|
        get "/api/v1/me", headers: { "Authorization" => header }
        expect(response).to have_http_status(:unauthorized), "expected 401 for #{header.inspect}"
      end
    end

    it "rejects an unknown but well-formed token with 401" do
      get "/api/v1/me", headers: bearer("#{ApiToken::PREFIX}#{SecureRandom.urlsafe_base64(32)}")

      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq("unauthorized")
    end

    it "rejects a revoked token with 401 (indistinguishable from a bad token)" do
      token, raw = issue_token
      token.revoke!

      get "/api/v1/me", headers: bearer(raw)

      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq("unauthorized")
    end

    it "rejects an expired token with 401" do
      _token, raw = issue_token(expires_at: 1.hour.ago)

      get "/api/v1/me", headers: bearer(raw)

      expect(response).to have_http_status(:unauthorized)
      expect(error_code).to eq("unauthorized")
    end

    it "does NOT authenticate via a cookie session" do
      # Establish a real web session, then call the API with no Authorization header.
      host! "example.com"
      post session_path, params: { email: account.email, password: "password123" }

      get "/api/v1/me"

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /api/v1/me with a valid token" do
    it "returns the owner account under a data wrapper" do
      _token, raw = issue_token

      get "/api/v1/me", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
      data = JSON.parse(response.body).fetch("data")
      expect(data["id"]).to eq(account.id)
      expect(data["account_name"]).to eq("owner")
      expect(data["email"]).to eq("owner@example.com")
      expect(data["status"]).to eq("offline")
      expect(data["created_at"]).to eq(account.created_at.iso8601)
    end

    it "never leaks sensitive fields" do
      _token, raw = issue_token

      get "/api/v1/me", headers: bearer(raw)

      %w[password_digest totp_secret last_totp_step totp_enabled_at].each do |field|
        expect(response.body).not_to include(field)
      end
      expect(JSON.parse(response.body).fetch("data").keys).to contain_exactly(
        "id", "account_name", "email", "status", "created_at"
      )
    end

    it "updates last_used_at lazily" do
      token, raw = issue_token
      expect(token.last_used_at).to be_nil

      get "/api/v1/me", headers: bearer(raw)

      expect(token.reload.last_used_at).to be_present
    end
  end

  describe "scope enforcement" do
    it "lets a read token read" do
      _token, raw = issue_token(scopes: [ "read" ])

      get "/api/v1/me", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
    end

    it "forbids a write with a read-only token (403 forbidden)" do
      _token, raw = issue_token(scopes: [ "read" ])

      post "/api/v1/anything", headers: bearer(raw)

      expect(response).to have_http_status(:forbidden)
      expect(error_code).to eq("forbidden")
    end

    it "allows the write gate for a write token (falls through to 404, not 403)" do
      _token, raw = issue_token(scopes: [ "write" ])

      post "/api/v1/anything", headers: bearer(raw)

      expect(response).to have_http_status(:not_found)
      expect(error_code).to eq("not_found")
    end

    it "treats write as implying read" do
      _token, raw = issue_token(scopes: [ "write" ])

      get "/api/v1/me", headers: bearer(raw)

      expect(response).to have_http_status(:ok)
    end
  end

  describe "rate limiting" do
    it "sets X-RateLimit headers on a successful response" do
      _token, raw = issue_token

      get "/api/v1/me", headers: bearer(raw)

      expect(response.headers["X-RateLimit-Limit"]).to eq("300")
      expect(response.headers["X-RateLimit-Remaining"].to_i).to be < 300
      expect(response.headers["X-RateLimit-Reset"]).to be_present
    end

    it "returns 429 with Retry-After once the per-token budget is exceeded" do
      stub_const("Api::RateLimiting::READ_LIMIT", 2)
      _token, raw = issue_token

      3.times { get "/api/v1/me", headers: bearer(raw) }

      expect(response).to have_http_status(:too_many_requests)
      expect(error_code).to eq("rate_limited")
      expect(response.headers["Retry-After"].to_i).to be >= 1
    end

    it "throttles unauthenticated token-guessing per IP before the 401" do
      stub_const("Api::RateLimiting::UNAUTH_IP_LIMIT", 2)
      bad = bearer("#{ApiToken::PREFIX}#{SecureRandom.urlsafe_base64(32)}")

      get "/api/v1/me", headers: bad
      expect(response).to have_http_status(:unauthorized)
      get "/api/v1/me", headers: bad
      expect(response).to have_http_status(:unauthorized)
      get "/api/v1/me", headers: bad
      expect(response).to have_http_status(:too_many_requests)
      expect(error_code).to eq("rate_limited")
    end
  end
end
