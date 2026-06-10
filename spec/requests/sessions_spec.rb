require "rails_helper"

# Brute-force protection on POST /session (SessionsController#create). The per-email
# budget counts ONLY failed attempts (5/15min) and a valid credential always bypasses
# it — so it throttles guessing WITHOUT becoming a lockout weapon against a victim.
RSpec.describe "Sessions rate limiting", type: :request do
  let!(:account) do
    Account.create!(account_name: "ada", email: "ada@example.com", password: "password123")
  end

  before { host! "example.com" }

  describe "per-email failure budget (brute-force gate)" do
    it "blocks further wrong-password attempts with 429 once 5 failures are exceeded" do
      5.times do
        post session_path, params: { email: account.email, password: "wrong-password" }
        expect(response).to have_http_status(:unprocessable_entity)
      end

      # 6th consecutive FAILED attempt trips the budget.
      post session_path, params: { email: account.email, password: "still-wrong" }
      expect(response).to have_http_status(:too_many_requests)
      expect(response.body).to include("Too many sign-in attempts")
    end

    it "treats case/whitespace variants of the email as the SAME budget (no bypass)" do
      5.times do
        post session_path, params: { email: account.email, password: "wrong-password" }
      end

      # Salting the email with caps/whitespace must not mint a fresh budget.
      post session_path, params: { email: "  ADA@Example.com  ", password: "still-wrong" }
      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe "no victim lockout (a valid credential always wins)" do
    it "lets the real owner sign in even after the failure budget is exhausted" do
      # An attacker burns the budget on the victim's email...
      6.times do
        post session_path, params: { email: account.email, password: "attacker-guess" }
      end
      expect(response).to have_http_status(:too_many_requests)

      # ...the owner's correct password still gets through (not locked out).
      post session_path, params: { email: account.email, password: "password123" }
      expect(response).to have_http_status(:redirect)
    end
  end

  describe "legitimate use within the limit" do
    it "signs in successfully on a correct attempt" do
      post session_path, params: { email: account.email, password: "password123" }
      expect(response).to have_http_status(:redirect)
    end

    it "does not block a handful of failed attempts under the threshold" do
      3.times do
        post session_path, params: { email: account.email, password: "nope" }
        expect(response).to have_http_status(:unprocessable_entity)
      end

      post session_path, params: { email: account.email, password: "password123" }
      expect(response).to have_http_status(:redirect) # still allowed through
    end
  end
end
