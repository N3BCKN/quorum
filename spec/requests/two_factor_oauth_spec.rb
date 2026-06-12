require "rails_helper"

# Regression guard for the intentional design: opt-in 2FA gates ONLY password login.
# A 2FA-enabled account signing in via OAuth must NOT face a TOTP challenge — the
# identity provider is the second factor.
RSpec.describe "OAuth login with 2FA enabled", type: :request do
  let(:secret) { Account.generate_totp_secret }
  let!(:account) do
    acc = Account.create!(email: "g@example.com", password: "password123",
                          totp_secret: secret, totp_enabled_at: Time.current)
    acc.identities.create!(provider: "google_oauth2", uid: "uid-123")
    acc
  end

  before do
    host! "example.com"
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] =
      OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "uid-123", info: { email: "g@example.com" })
  end

  after do
    OmniAuth.config.mock_auth[:google_oauth2] = nil
    OmniAuth.config.test_mode = false
  end

  it "signs in directly with a full session and no TOTP challenge" do
    get "/auth/google_oauth2/callback"

    expect(response).to redirect_to(root_url)
    expect(response).not_to redirect_to(new_totp_challenge_path)
    expect(account.sessions.count).to eq(1)

    # And the app is immediately reachable (truly signed in).
    get root_path
    expect(response).to have_http_status(:ok)
  end
end
