require "rails_helper"

# Active-sessions management is strictly self-only: an account sees and revokes
# ONLY its own sessions. Revoking a session deletes its row, which orphans that
# device's signed session_id cookie (find_session_by_cookie can no longer resolve
# it), so the device is signed out on its next request.
RSpec.describe "Settings::Sessions", type: :request do
  include ActiveJob::TestHelper

  let(:account) { Account.create!(email: "me@example.com", password: "password123") }
  let(:other)   { Account.create!(email: "other@example.com", password: "password123") }

  def sign_in(email:, password:)
    post session_path, params: { email: email, password: password }
  end

  # Align the request host with root_url so post-login redirects aren't treated as
  # cross-host (open) redirects in the test env.
  before do
    host! "example.com"
    sign_in(email: account.email, password: "password123")
  end

  describe "GET /settings/sessions" do
    it "lists only the signed-in account's own sessions" do
      own_extra = account.sessions.create!(user_agent: "OwnDeviceMarker/1.0", ip_address: "10.0.0.42")
      foreign   = other.sessions.create!(user_agent: "ForeignDeviceMarker/1.0", ip_address: "203.0.113.7")

      get settings_sessions_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("OwnDeviceMarker").or include("Unknown device")
      expect(response.body).not_to include("ForeignDeviceMarker")
      expect(response.body).not_to include(foreign.ip_address)
      expect(response.body).to include(own_extra.ip_address)
    end
  end

  describe "DELETE /settings/sessions/:id" do
    it "destroys the targeted own session (invalidating its cookie)" do
      revoked = account.sessions.create!(user_agent: "Other own device", ip_address: "10.0.0.9")

      expect {
        delete settings_session_path(revoked)
      }.to have_enqueued_job(DisconnectAccountConnectionsJob).with(account.id)

      expect(response).to redirect_to(settings_sessions_path)
      expect(Session.exists?(revoked.id)).to be(false)
      # The mechanism: a deleted row can no longer be resolved from the cookie.
      expect(Session.find_by(id: revoked.id)).to be_nil
    end

    it "cannot revoke another account's session by id" do
      foreign = other.sessions.create!(user_agent: "Foreign device", ip_address: "10.0.0.99")

      delete settings_session_path(foreign)

      expect(response).to have_http_status(:not_found)
      expect(Session.exists?(foreign.id)).to be(true)
    end
  end

  describe "DELETE /settings/sessions/others" do
    it "revokes every other own session but keeps the current one" do
      current = account.sessions.order(:created_at).last  # created by sign_in
      stale_a = account.sessions.create!(user_agent: "A", ip_address: "10.0.0.1")
      stale_b = account.sessions.create!(user_agent: "B", ip_address: "10.0.0.2")

      expect {
        delete others_settings_sessions_path
      }.to have_enqueued_job(DisconnectAccountConnectionsJob).with(account.id)

      expect(response).to redirect_to(settings_sessions_path)
      expect(account.sessions.reload.pluck(:id)).to contain_exactly(current.id)
      expect(Session.exists?(stale_a.id)).to be(false)
      expect(Session.exists?(stale_b.id)).to be(false)
    end

    it "does not touch another account's sessions" do
      foreign = other.sessions.create!(user_agent: "Foreign", ip_address: "10.0.0.99")

      delete others_settings_sessions_path

      expect(Session.exists?(foreign.id)).to be(true)
    end
  end
end
