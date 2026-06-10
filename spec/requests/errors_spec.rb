require "rails_helper"

# Contextual error pages. For PRIVATE resources (channel, room, account) a missing
# record and a denied view must produce the SAME neutral 404 — the response may
# never reveal whether the resource exists (anti-enumeration). The 500 page must
# render self-sufficiently, without touching the session or the database.
RSpec.describe "Error pages", type: :request do
  let(:viewer)   { Account.create!(account_name: "viewer", email: "viewer@example.com", password: "password123") }
  let(:outsider) { Account.create!(account_name: "outsider", email: "out@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before { host! "example.com" }

  describe "channel" do
    it "renders a contextual 404 for a non-existent channel" do
      sign_in(viewer)

      get channel_path(id: 999_999)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Channel not found")
    end

    it "returns a NEUTRAL 404 (not 403/redirect) for a private channel the viewer can't access" do
      private_channel = Channel.create!(name: "Secret Ops", owner: outsider, visibility: :private)
      sign_in(viewer)

      get channel_path(private_channel)

      # Identical to a missing channel: no redirect, no 'not authorized', and the
      # existence of the private channel is never confirmed.
      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Channel not found")
      expect(response.body).not_to include("not authorized")
      expect(response.body).not_to include("Secret Ops")
    end
  end

  describe "room" do
    let(:channel) { Channel.create!(name: "Engineering", owner: viewer) }

    before { channel.memberships.create!(account: viewer, display_name: "Viewer", role: :admin) }

    it "renders a 'Room not found' 404 with a way back to the (accessible) channel" do
      sign_in(viewer)

      get channel_room_path(channel, id: 999_999)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Room not found")
      # The channel is accessible, so we anchor the page on it.
      expect(response.body).to include("Engineering")
    end

    it "returns a NEUTRAL 404 for a room in a private channel the viewer can't access" do
      private_channel = Channel.create!(name: "Secret Ops", owner: outsider, visibility: :private)
      room = private_channel.rooms.create!(name: "war-room")
      sign_in(viewer)

      get channel_room_path(private_channel, room)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Room not found")
      expect(response.body).not_to include("not authorized")
      # Neither the private channel nor the room is confirmed to exist.
      expect(response.body).not_to include("Secret Ops")
      expect(response.body).not_to include("war-room")
    end
  end

  describe "user" do
    it "renders a 'User not found' 404 for a non-existent account" do
      sign_in(viewer)

      get account_path(id: 999_999)

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("User not found")
    end
  end

  describe "generic 404 (GET /404)" do
    it "renders the generic 'Page not found' page" do
      sign_in(viewer)

      get "/404"

      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("Page not found")
    end
  end

  describe "500 (GET /500)" do
    it "renders a self-sufficient page without requiring a session or a redirect" do
      # No sign-in: the page must render independently of auth/DB state.
      get "/500"

      expect(response).to have_http_status(:internal_server_error)
      expect(response.body).to include("Something went wrong on our end")
      # Must NOT bounce the visitor to the login screen.
      expect(response).not_to redirect_to(new_session_path)
    end
  end

  describe "422 (GET /422)" do
    it "renders the unprocessable page" do
      get "/422"

      expect(response).to have_http_status(422)
      expect(response.body).to include("couldn’t be processed")
    end
  end
end
