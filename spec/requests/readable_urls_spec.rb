require "rails_helper"

# URLs address channels/rooms by their stable slug and accounts by their global
# account_name handle (readable + non-enumerable) instead of sequential ids.
# These specs prove: (1) slug/handle routing reaches the right record, (2) the
# slug is NOT an authorization mechanism — the policy still blocks non-members
# and a slug/handle that resolves nowhere is a clean 404, and (3) the slug is
# stable, so a rename never breaks existing links.
RSpec.describe "Readable URLs (slug/handle routing)", type: :request do
  let(:owner)  { Account.create!(account_name: "paul.mitchell", email: "paul@example.com", password: "password123") }
  let(:member) { Account.create!(account_name: "amelia.ward",   email: "amelia@example.com", password: "password123") }
  let(:outsider) { Account.create!(account_name: "katherine.zane", email: "kate@example.com", password: "password123") }

  let(:channel) { Channel.create!(name: "Northbridge Capital", owner: owner, visibility: :private) }
  let!(:room)   { channel.rooms.create!(name: "Deals Q2") }

  def sign_in(account)
    post session_path, params: { email: account.email, password: "password123" }
  end

  before do
    host! "example.com"
    [ owner, member, outsider ].each(&:confirm_email!)
    channel.memberships.create!(account: owner,  display_name: "Paul",   role: :admin)
    channel.memberships.create!(account: member, display_name: "Amelia", role: :member)
  end

  describe "channel & room routing by slug" do
    before { sign_in(member) }

    it "resolves a channel by its slug" do
      get channel_path(channel)
      expect(response).to have_http_status(:ok)
      expect(request.path).to eq("/channels/northbridge-capital")
    end

    it "resolves a room by its per-channel slug" do
      get channel_room_path(channel, room)
      expect(response).to have_http_status(:ok)
      expect(request.path).to eq("/channels/northbridge-capital/rooms/deals-q2")
    end

    it "404s on a non-existent channel slug (no enumeration signal)" do
      get "/channels/does-not-exist"
      expect(response).to have_http_status(:not_found)
    end

    it "404s on a non-existent room slug within a real channel" do
      get "/channels/northbridge-capital/rooms/nope"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "account routing by handle" do
    before { sign_in(member) }

    it "resolves a profile by the global account_name handle (dots preserved, not :format)" do
      get account_path(owner)
      expect(response).to have_http_status(:ok)
      expect(request.path).to eq("/accounts/paul.mitchell")
    end

    it "404s on a handle that resolves to no account" do
      get "/accounts/ghost.user"
      expect(response).to have_http_status(:not_found)
    end

    it "does NOT expose a handle-bearing account by its sequential id (no enumeration)" do
      get "/accounts/#{owner.id}" # owner has a handle, so the id must not resolve
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "the slug does NOT bypass authorization" do
    before { sign_in(outsider) } # not a member of the private channel

    it "still 404s a non-member visiting another channel's slug" do
      get channel_path(channel)
      expect(response).to have_http_status(:not_found)
    end

    it "still 404s a non-member visiting a room slug they cannot access" do
      get channel_room_path(channel, room)
      expect(response).to have_http_status(:not_found)
    end

    it "still blocks viewing a profile of someone with no shared active channel" do
      # outsider shares no channel with owner → AccountPolicy#show? denies.
      get account_path(owner)
      expect(response).not_to have_http_status(:ok)
    end
  end

  describe "stable slug across renames (links never break)" do
    before { sign_in(member) }

    it "keeps the original channel slug after the channel is renamed" do
      original_path = channel_path(channel) # /channels/northbridge-capital
      channel.update!(name: "Northbridge Holdings")
      expect(channel.reload.slug).to eq("northbridge-capital")

      get original_path
      expect(response).to have_http_status(:ok)
    end

    it "keeps the original room slug after the room is renamed" do
      original_path = channel_room_path(channel, room) # .../rooms/deals-q2
      room.update!(name: "Deals Q3")
      expect(room.reload.slug).to eq("deals-q2")

      get original_path
      expect(response).to have_http_status(:ok)
    end
  end
end
