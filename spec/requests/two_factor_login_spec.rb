require "rails_helper"

# The password→TOTP challenge→full-session flow. A 2FA-enabled account must NOT get a
# session from the password alone; only a valid TOTP or recovery code completes login.
RSpec.describe "Two-factor login", type: :request do
  let(:secret) { Account.generate_totp_secret }
  let(:totp)   { ROTP::TOTP.new(secret) }
  let!(:account) do
    Account.create!(email: "ada@example.com", password: "password123",
                    totp_secret: secret, totp_enabled_at: 1.hour.ago)
  end
  let!(:recovery_codes) { RecoveryCode.generate_batch_for(account) }

  before { host! "example.com" }

  def submit_password
    post session_path, params: { email: account.email, password: "password123" }
  end

  describe "after a correct password" do
    it "does NOT create a session and redirects to the TOTP challenge" do
      submit_password

      expect(response).to redirect_to(new_totp_challenge_path)
      expect(account.sessions.count).to eq(0)
    end

    it "leaves the app unreachable until the challenge is passed" do
      submit_password
      get root_path
      expect(response).to redirect_to(new_session_path)
    end

    it "still clears the password failure budget (2FA pending ≠ failed password)" do
      4.times { post session_path, params: { email: account.email, password: "wrong" } }
      submit_password # correct password resets the budget even though 2FA is pending
      5.times { post session_path, params: { email: account.email, password: "wrong" } }

      # 6th wrong only trips if the budget was actually cleared by the correct attempt.
      post session_path, params: { email: account.email, password: "wrong" }
      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe "the challenge" do
    before { submit_password }

    it "completes sign-in with a valid TOTP code" do
      post totp_challenge_path, params: { code: totp.now }

      expect(response).to redirect_to(root_url)
      expect(account.sessions.count).to eq(1)
    end

    it "blocks sign-in with a wrong code (no session created)" do
      post totp_challenge_path, params: { code: "000000" }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.sessions.count).to eq(0)
    end

    it "signs in with a recovery code and consumes it (second use fails)" do
      post totp_challenge_path, params: { code: recovery_codes.first }
      expect(account.sessions.count).to eq(1)
      expect(account.recovery_codes.unused.count).to eq(RecoveryCode::BATCH_SIZE - 1)

      # New attempt with the same recovery code: re-auth and it's already consumed.
      delete session_path
      submit_password
      post totp_challenge_path, params: { code: recovery_codes.first }
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "rejects a replayed TOTP code" do
      code = totp.now
      post totp_challenge_path, params: { code: code }
      expect(account.sessions.count).to eq(1)

      delete session_path
      submit_password
      post totp_challenge_path, params: { code: code } # same code again
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "without a pending token" do
    it "redirects a direct challenge visit back to sign in" do
      get new_totp_challenge_path
      expect(response).to redirect_to(new_session_path)
    end
  end
end
