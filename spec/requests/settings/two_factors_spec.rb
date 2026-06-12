require "rails_helper"

RSpec.describe "Settings::TwoFactors", type: :request do
  let!(:account) { Account.create!(email: "user@example.com", password: "password123") }

  before { host! "example.com" }

  def sign_in_password
    post session_path, params: { email: account.email, password: "password123" }
  end

  # The candidate secret is rendered into the setup page (manual-entry key) — read it
  # back to compute a valid confirming code, mirroring what a real authenticator does.
  def candidate_secret_from_setup
    get new_settings_two_factor_path
    response.body[/data-clipboard-target="source">/] # ensure present
    response.body[/value="([A-Z2-7]{16,})"\s+data-clipboard-target="source"/, 1]
  end

  describe "enrollment" do
    before { sign_in_password }

    it "renders the QR setup page" do
      get new_settings_two_factor_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("<svg") # inline QR
    end

    it "confirms a code, shows recovery codes, and only activates after acknowledgement" do
      secret = candidate_secret_from_setup
      post settings_two_factor_path, params: { code: ROTP::TOTP.new(secret).now }

      expect(response).to have_http_status(:ok)
      expect(account.reload.totp_secret).to eq(secret)
      expect(account.two_factor_enabled?).to be(false)          # NOT on yet
      expect(account.recovery_codes.count).to eq(RecoveryCode::BATCH_SIZE)

      patch activate_settings_two_factor_path
      expect(response).to redirect_to(settings_two_factor_path)
      expect(account.reload.two_factor_enabled?).to be(true)    # on after acknowledgement
    end

    it "rejects a wrong confirming code and does not persist a secret" do
      candidate_secret_from_setup
      post settings_two_factor_path, params: { code: "000000" }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.reload.totp_secret).to be_nil
    end

    it "does not activate when there is no confirmed enrollment" do
      patch activate_settings_two_factor_path
      expect(account.reload.two_factor_enabled?).to be(false)
    end
  end

  describe "managing an enabled account" do
    let(:secret) { Account.generate_totp_secret }
    let!(:codes) do
      account.update!(totp_secret: secret, totp_enabled_at: 1.hour.ago)
      RecoveryCode.generate_batch_for(account)
    end

    before do
      # A 2FA account signs in through the challenge.
      sign_in_password
      post totp_challenge_path, params: { code: ROTP::TOTP.new(secret).now }
    end

    it "disables only with the correct current password" do
      delete settings_two_factor_path, params: { account: { current_password: "wrong" } }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.reload.two_factor_enabled?).to be(true)

      delete settings_two_factor_path, params: { account: { current_password: "password123" } }
      expect(response).to redirect_to(settings_two_factor_path)
      account.reload
      expect(account.two_factor_enabled?).to be(false)
      expect(account.totp_secret).to be_nil
      expect(account.recovery_codes).to be_empty
    end

    it "throttles repeated wrong-password disable attempts (M3 — hijacked-session brute force)" do
      6.times { delete settings_two_factor_path, params: { account: { current_password: "wrong" } } }

      expect(response).to have_http_status(:too_many_requests)
      expect(account.reload.two_factor_enabled?).to be(true) # never disabled
    end

    it "regenerates recovery codes only with the correct current password" do
      old_digests = account.recovery_codes.pluck(:code_digest)

      post settings_recovery_codes_path, params: { account: { current_password: "wrong" } }
      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.recovery_codes.pluck(:code_digest)).to match_array(old_digests)

      post settings_recovery_codes_path, params: { account: { current_password: "password123" } }
      expect(response).to have_http_status(:ok)
      expect(account.reload.recovery_codes.pluck(:code_digest)).not_to match_array(old_digests)
    end
  end

  describe "an OAuth-only account (no password)" do
    let!(:oauth_account) do
      acc = Account.create!(email: "oauth@example.com")
      acc.identities.create!(provider: "google_oauth2", uid: "uid-1")
      acc
    end

    before do
      OmniAuth.config.test_mode = true
      OmniAuth.config.mock_auth[:google_oauth2] =
        OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "uid-1", info: { email: "oauth@example.com" })
      get "/auth/google_oauth2/callback" # signs in without a password
    end

    after do
      OmniAuth.config.mock_auth[:google_oauth2] = nil
      OmniAuth.config.test_mode = false
    end

    it "shows a 'set a password first' hint and cannot start enrollment" do
      get settings_two_factor_path
      expect(response.body).to include("set a password first")

      get new_settings_two_factor_path
      expect(response).to redirect_to(settings_two_factor_path)
    end
  end
end
