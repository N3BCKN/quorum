require "rails_helper"

# The "See all members" roster (turbo-frame body). Roster visibility is member-only
# (ChannelPolicy#presence?) — the same gate PresenceChannel uses — NOT show?, so a
# public channel's member list is never exposed to a non-member who can otherwise
# view the channel.
RSpec.describe "Memberships index (See all members)", type: :request do
  let(:owner)    { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member)   { Account.create!(account_name: "joiner", email: "joiner@example.com", password: "password123") }
  let(:outsider) { Account.create!(account_name: "stranger", email: "stranger@example.com", password: "password123") }
  let(:channel)  { Channel.create!(name: "Public", owner: owner, visibility: :public) }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "OwnerNick", role: :admin)
    channel.memberships.create!(account: member, display_name: "MemberNick", role: :member)
  end

  it "renders the roster for an active member" do
    sign_in(member)

    get channel_memberships_path(channel)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("OwnerNick")
    expect(response.body).to include("MemberNick")
  end

  it "denies a non-member even on a public channel (no roster leak)" do
    sign_in(outsider)

    get channel_memberships_path(channel)

    expect(response).not_to have_http_status(:ok)
    expect(response.body).not_to include("OwnerNick")
  end
end
