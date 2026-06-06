require "rails_helper"

RSpec.describe ChannelPolicy, type: :policy do
  let(:owner)      { Account.create!(email: "owner@example.com", password: "password123") }
  let(:admin)      { Account.create!(email: "admin@example.com", password: "password123") }
  let(:member)     { Account.create!(email: "member@example.com", password: "password123") }
  let(:outsider)   { Account.create!(email: "outsider@example.com", password: "password123") }
  let(:channel)    { Channel.create!(name: "General", owner: owner) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  def policy_for(account)
    described_class.new(channel, account: account)
  end

  %i[manage? update? destroy? edit?].each do |rule|
    describe "##{rule}" do
      it "allows the owner" do
        expect(policy_for(owner).apply(rule)).to be(true)
      end

      it "allows a channel admin" do
        expect(policy_for(admin).apply(rule)).to be(true)
      end

      it "denies a plain member" do
        expect(policy_for(member).apply(rule)).to be(false)
      end

      it "denies a non-member" do
        expect(policy_for(outsider).apply(rule)).to be(false)
      end
    end
  end

  describe "#show?" do
    it "allows anyone for a public channel" do
      expect(policy_for(outsider).apply(:show?)).to be(true)
    end

    it "denies a non-member for a private channel" do
      private_channel = Channel.create!(name: "Secret", owner: owner, visibility: :private)
      policy = described_class.new(private_channel, account: outsider)
      expect(policy.apply(:show?)).to be(false)
    end
  end

  describe "banned memberships (status-aware)" do
    let(:banned_admin)  { Account.create!(email: "ba@example.com", password: "password123") }
    let(:banned_member) { Account.create!(email: "bm@example.com", password: "password123") }
    let(:private_channel) { Channel.create!(name: "Secret", owner: owner, visibility: :private) }

    before do
      channel.memberships.create!(account: banned_admin, display_name: "BA", role: :admin, status: :banned)
      private_channel.memberships.create!(account: banned_member, display_name: "BM", role: :member, status: :banned)
    end

    it "denies manage? to a banned admin" do
      expect(policy_for(banned_admin).apply(:manage?)).to be(false)
    end

    it "denies show? to a banned member of a private channel" do
      policy = described_class.new(private_channel, account: banned_member)
      expect(policy.apply(:show?)).to be(false)
    end
  end
end
