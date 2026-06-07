require "rails_helper"

RSpec.describe UnbanMembership do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:admin)   { Account.create!(email: "admin@example.com", password: "password123") }
  let(:account) { Account.create!(email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:membership) { channel.memberships.create!(account: account, display_name: "Mem", role: :member, status: :banned) }

  before { Ban.create!(channel: channel, account_id: account.id, banned_by: admin, reason: "spam") }

  it "flips the membership back to active" do
    result = described_class.new(membership: membership).call

    expect(result).to be(true)
    expect(membership.reload).to be_status_active
  end

  it "leaves Ban audit rows intact (append-only history)" do
    expect {
      described_class.new(membership: membership).call
    }.not_to change(Ban, :count)
  end

  it "is a no-op on an already-active membership" do
    membership.update!(status: :active)

    service = described_class.new(membership: membership)
    expect(service.call).to be(false)
    expect(service.error).to be_present
  end
end
