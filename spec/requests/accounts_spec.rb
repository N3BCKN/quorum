require "rails_helper"

# The profile slice: a profile is a GLOBAL view (account_name), never the viewer's
# per-channel display_name — except in the explicit "In this channel" section.
# Visibility is gated by AccountPolicy#show? (shared active channel).
RSpec.describe "Accounts", type: :request do
  let(:viewer) { Account.create!(account_name: "viewer", email: "viewer@example.com", password: "password123") }
  let(:other)  { Account.create!(account_name: "otherperson", email: "other@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  def share_channel!(display_name:)
    channel = Channel.create!(name: "Shared", owner: viewer)
    channel.memberships.create!(account: viewer, display_name: "ViewerName", role: :admin)
    channel.memberships.create!(account: other, display_name: display_name, role: :member)
    channel
  end

  before do
    host! "example.com"
    sign_in(viewer)
  end

  describe "GET /accounts/:id" do
    it "shows the GLOBAL account_name, not the per-channel display_name" do
      share_channel!(display_name: "ChannelNickname")

      get account_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("otherperson")
      # No channel context → display_name must not leak anywhere on the page.
      expect(response.body).not_to include("ChannelNickname")
    end

    it "reveals the per-channel display_name only inside the channel-context section" do
      channel = share_channel!(display_name: "ChannelNickname")

      get account_path(other, channel_id: channel.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("otherperson")     # global identity, header
      expect(response.body).to include("In this channel")  # the scoped section
      expect(response.body).to include("ChannelNickname")  # display_name, only here
    end

    it "denies viewing an account with no shared active channel (no data leak)" do
      get account_path(other)

      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET /accounts/:id/card" do
    it "renders the popover with the global account_name when a channel is shared" do
      share_channel!(display_name: "ChannelNickname")

      get card_account_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("otherperson")
      expect(response.body).not_to include("ChannelNickname")
    end

    it "forwards channel context to the full-profile link so the channel section is reachable" do
      channel = share_channel!(display_name: "ChannelNickname")

      get card_account_path(other, channel_id: channel.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(account_path(other, channel_id: channel.id))
    end

    it "is gated by the same policy as the full page" do
      get card_account_path(other)

      expect(response).to redirect_to(root_path)
    end
  end
end
