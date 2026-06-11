require "rails_helper"

# The 100-channel-per-account cap (EnforcesChannelLimit) must be honoured on EVERY
# server path that creates a Membership: join public, create channel, accept
# invitation. MAX_CHANNELS is stubbed to a small number so the tests stay fast.
RSpec.describe "Channel membership limit" do
  let(:account) { Account.create!(email: "joiner@example.com", password: "password123", account_name: "joiner") }
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }

  before { stub_const("EnforcesChannelLimit::MAX_CHANNELS", 2) }

  # Fill the account to the cap with active memberships in unrelated channels.
  def fill_to_cap
    EnforcesChannelLimit::MAX_CHANNELS.times do |i|
      ch = Channel.create!(name: "Filler #{i}", owner: owner)
      ch.memberships.create!(account: account, display_name: "x", role: :member)
    end
  end

  describe "JoinChannel" do
    let(:channel) { Channel.create!(name: "Public", owner: owner, visibility: :public) }

    it "refuses once at the cap and creates no membership" do
      fill_to_cap
      service = JoinChannel.new(account: account, channel: channel)
      expect(service.call).to be(false)
      expect(service.error).to eq(EnforcesChannelLimit::LIMIT_MESSAGE)
      expect(channel.memberships.find_by(account: account)).to be_nil
    end

    it "allows a join while below the cap" do
      Channel.create!(name: "One", owner: owner)
              .memberships.create!(account: account, display_name: "x")
      expect(JoinChannel.new(account: account, channel: channel).call).to be(true)
    end
  end

  describe "CreateChannel" do
    it "refuses once at the cap and creates no channel" do
      fill_to_cap
      service = CreateChannel.new(account: account, attributes: { name: "New" })
      expect { expect(service.call).to be(false) }.not_to change(Channel, :count)
      expect(service.error).to eq(EnforcesChannelLimit::LIMIT_MESSAGE)
    end

    it "allows creation while below the cap" do
      Channel.create!(name: "One", owner: owner)
              .memberships.create!(account: account, display_name: "x")
      expect(CreateChannel.new(account: account, attributes: { name: "New" }).call).to be(true)
    end
  end

  describe "AcceptInvitation" do
    let(:channel) { Channel.create!(name: "Secret", owner: owner, visibility: :private) }

    it "refuses once at the cap, creates no membership, and burns no use" do
      fill_to_cap
      invitation, raw = Invitation.issue(channel: channel, inviter: owner, max_uses: 3)
      invitation.save!

      service = AcceptInvitation.new(token: raw, account: account)
      expect(service.call).to be(false)
      expect(service.error).to eq(EnforcesChannelLimit::LIMIT_MESSAGE)
      expect(channel.memberships.find_by(account: account)).to be_nil
      expect(invitation.reload.uses_count).to eq(0)
    end

    it "allows acceptance while below the cap" do
      Channel.create!(name: "One", owner: owner)
              .memberships.create!(account: account, display_name: "x")
      invitation, raw = Invitation.issue(channel: channel, inviter: owner)
      invitation.save!
      expect(AcceptInvitation.new(token: raw, account: account).call).to be(true)
    end
  end
end
