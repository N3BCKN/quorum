require "rails_helper"

# The per-device theme is read server-side from the `theme` cookie and rendered
# straight onto <html data-theme="…"> — that's what prevents a light→themed flash
# (FOUC) on load. Clicking a card only previews (client-side); the choice is
# committed by PATCH (the "Save changes" button).
RSpec.describe "Settings::Appearances", type: :request do
  let(:account) { Account.create!(email: "user@example.com", password: "password123") }

  before do
    host! "example.com"
    post session_path, params: { email: account.email, password: "password123" }
  end

  describe "GET /settings/appearance" do
    it "renders the default theme when no cookie is set" do
      get settings_appearance_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('data-theme="default"')
    end

    it "renders the chosen theme from the cookie (server-side, no FOUC)" do
      cookies[:theme] = "dim"
      get settings_appearance_path
      expect(response.body).to include('data-theme="dim"')
    end

    it "ignores an unknown cookie value and stays on default" do
      cookies[:theme] = "totally-bogus"
      get settings_appearance_path
      expect(response.body).to include('data-theme="default"')
      expect(response.body).not_to include("totally-bogus")
    end
  end

  describe "PATCH /settings/appearance (Save changes)" do
    it "persists the chosen theme to the cookie and confirms" do
      patch settings_appearance_path, params: { theme: "contrast" }
      expect(response).to redirect_to(settings_appearance_path)
      expect(cookies[:theme]).to eq("contrast")
      follow_redirect!
      expect(response.body).to include('data-theme="contrast"')
      expect(response.body).to include("Appearance saved.")
    end

    it "rejects an unknown theme and falls back to default" do
      patch settings_appearance_path, params: { theme: "hacker" }
      expect(cookies[:theme]).to eq("default")
    end
  end
end
