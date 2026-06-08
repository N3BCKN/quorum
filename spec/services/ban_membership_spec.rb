require "rails_helper"

RSpec.describe BanMembership do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:admin)   { Account.create!(email: "admin@example.com", password: "password123") }
  let(:account) { Account.create!(email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:membership) { channel.memberships.create!(account: account, display_name: "Mem", role: :member) }

  it "flips the membership to banned AND writes a Ban audit row" do
    result = nil
    expect {
      result = described_class.new(membership: membership, banned_by: admin, reason: "spam").call
    }.to change(Ban, :count).by(1)

    expect(result).to be(true)
    expect(membership.reload).to be_status_banned

    ban = Ban.last
    expect(ban.channel).to eq(channel)
    expect(ban.account_id).to eq(account.id)
    expect(ban.banned_by).to eq(admin)
    expect(ban.reason).to eq("spam")
  end

  it "forces disconnect of the banned account's live sockets" do
    expect {
      described_class.new(membership: membership, banned_by: admin).call
    }.to have_enqueued_job(DisconnectAccountConnectionsJob).with(account.id)
  end

  it "clears the banned account's presence dot in this channel only" do
    expect {
      described_class.new(membership: membership, banned_by: admin).call
    }.to have_enqueued_job(PresenceBroadcastJob).with(account.id, channel.id)
  end

  it "is idempotent: re-banning an already-banned member does nothing" do
    described_class.new(membership: membership, banned_by: admin).call

    service = described_class.new(membership: membership, banned_by: admin)
    expect { @result = service.call }.not_to change(Ban, :count)
    expect(@result).to be(false)
    expect(service.error).to be_present
  end
end
