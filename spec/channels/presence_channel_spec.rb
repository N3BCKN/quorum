require "rails_helper"

RSpec.describe PresenceChannel, type: :channel do
  let(:owner)    { Account.create!(email: "owner@example.com", password: "password123") }
  let(:member)   { Account.create!(email: "member@example.com", password: "password123") }
  let(:banned)   { Account.create!(email: "banned@example.com", password: "password123") }
  let(:outsider) { Account.create!(email: "outsider@example.com", password: "password123") }

  let(:channel) { Channel.create!(name: "General", owner: owner) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member, status: :active)
    channel.memberships.create!(account: banned, display_name: "Banned", role: :member, status: :banned)
  end

  it "lets an active member subscribe to the channel's presence stream" do
    # Stub the Redis-backed side effects so the auth check stays hermetic.
    allow(Presence).to receive(:touch).and_return(false)

    stub_connection(current_account: member)
    subscribe(channel_id: channel.id)

    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_from("channel:#{channel.id}:presence")
  end

  it "rejects a non-member (reject returns before any Redis touch)" do
    stub_connection(current_account: outsider)
    subscribe(channel_id: channel.id)

    expect(subscription).to be_rejected
  end

  it "rejects a banned member" do
    stub_connection(current_account: banned)
    subscribe(channel_id: channel.id)

    expect(subscription).to be_rejected
  end

  it "rejects a subscription to a non-existent channel" do
    stub_connection(current_account: member)
    subscribe(channel_id: 0)

    expect(subscription).to be_rejected
  end

  it "fans out a broadcast only on the first connection (transition)" do
    allow(Presence).to receive(:touch).and_return(true)

    stub_connection(current_account: member)
    expect {
      subscribe(channel_id: channel.id)
    }.to have_enqueued_job(PresenceBroadcastJob).with(member.id)
  end
end
