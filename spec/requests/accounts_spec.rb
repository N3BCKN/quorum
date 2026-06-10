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

    it "denies viewing an account with no shared active channel — neutral 404, no data leak" do
      get account_path(other)

      # Same neutral "User not found" page as a non-existent account: viewing by
      # handle must never reveal whether the account exists (anti-enumeration).
      expect(response).to have_http_status(:not_found)
      expect(response.body).to include("User not found")
      expect(response.body).not_to include("otherperson")
      expect(response.body).not_to include("not authorized")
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

    it "is gated by the same policy as the full page — bare 404 for the fragment" do
      get card_account_path(other)

      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include("otherperson")
    end

    it "shows the custom_status under the name only when it is filled" do
      share_channel!(display_name: "ChannelNickname")
      other.update!(custom_status: "🌴 On vacation")

      get card_account_path(other)

      expect(response.body).to include("On vacation")
    end

    it "omits the custom_status when it is blank" do
      share_channel!(display_name: "ChannelNickname")

      get card_account_path(other)

      expect(response.body).not_to include("On vacation")
    end
  end

  describe "optional profile fields on GET /accounts/:id" do
    it "renders an empty profile without the optional sections" do
      share_channel!(display_name: "ChannelNickname")

      get account_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(">About<")
      expect(response.body).not_to include("Contact information")
    end

    it "renders bio, location and links when they are filled" do
      share_channel!(display_name: "ChannelNickname")
      other.update!(
        bio: "Backend engineer in Warsaw.",
        location: "Warsaw, Poland",
        website_url: "https://example.com/me",
        github_url: "https://github.com/octocat"
      )

      get account_path(other)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Backend engineer in Warsaw.")
      expect(response.body).to include("Warsaw, Poland")
      expect(response.body).to include("https://github.com/octocat")
    end

    it "escapes bio content instead of rendering it as markup (XSS)" do
      share_channel!(display_name: "ChannelNickname")
      other.update_columns(bio: "<script>alert(1)</script>")

      get account_path(other)

      expect(response.body).not_to include("<script>alert(1)</script>")
      expect(response.body).to include("&lt;script&gt;")
    end
  end
end
