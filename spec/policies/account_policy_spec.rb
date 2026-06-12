require "rails_helper"

RSpec.describe AccountPolicy, type: :policy do
  let(:account) { Account.create!(email: "me@example.com", password: "password123") }
  let(:other)   { Account.create!(email: "other@example.com", password: "password123") }

  def policy_for(record, as:)
    described_class.new(record, account: as)
  end

  %i[update_profile? update_password? update_notifications? manage_identities? manage_sessions? manage_two_factor? manage_api_tokens?].each do |rule|
    describe "##{rule}" do
      it "allows the owner acting on their own account" do
        expect(policy_for(account, as: account).apply(rule)).to be(true)
      end

      it "denies acting on someone else's account" do
        expect(policy_for(other, as: account).apply(rule)).to be(false)
      end
    end
  end

  describe "#avatar?" do
    it "allows viewing your own avatar" do
      expect(policy_for(account, as: account).apply(:avatar?)).to be(true)
    end

    it "allows viewing the avatar of an account you share an active channel with" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member)

      expect(policy_for(other, as: account).apply(:avatar?)).to be(true)
    end

    it "denies viewing the avatar of an account with no shared channel" do
      expect(policy_for(other, as: account).apply(:avatar?)).to be(false)
    end

    it "ignores a banned membership when deciding shared-channel access" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member, status: :banned)

      expect(policy_for(other, as: account).apply(:avatar?)).to be(false)
    end
  end

  describe "#direct_message?" do
    it "allows starting a DM with someone you share an active channel with" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member)

      expect(policy_for(other, as: account).apply(:direct_message?)).to be(true)
    end

    it "denies starting a DM with an account you share no channel with" do
      expect(policy_for(other, as: account).apply(:direct_message?)).to be(false)
    end

    it "denies when the only shared membership is banned" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member, status: :banned)

      expect(policy_for(other, as: account).apply(:direct_message?)).to be(false)
    end

    it "denies a self-DM even when the account has channel memberships" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)

      expect(policy_for(account, as: account).apply(:direct_message?)).to be(false)
    end

    it "denies the blocked account starting a DM with the blocker (one-directional)" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member)
      # `other` blocked `account` → account (the viewer) can't DM `other`.
      Block.create!(blocker_account: other, blocked_account: account)

      expect(policy_for(other, as: account).apply(:direct_message?)).to be(false)
    end

    it "still allows the blocker to DM the account they blocked (block is one-way)" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member)
      # `account` blocked `other` → `account` can still open a DM with `other`.
      Block.create!(blocker_account: account, blocked_account: other)

      expect(policy_for(other, as: account).apply(:direct_message?)).to be(true)
    end
  end

  describe "blocking actions" do
    it "allows blocking/unblocking another account" do
      expect(policy_for(other, as: account).apply(:block?)).to be(true)
      expect(policy_for(other, as: account).apply(:unblock?)).to be(true)
    end

    it "denies blocking/unblocking yourself" do
      expect(policy_for(account, as: account).apply(:block?)).to be(false)
      expect(policy_for(account, as: account).apply(:unblock?)).to be(false)
    end

    it "only lets the owner view their own blocked-users list" do
      expect(policy_for(account, as: account).apply(:view_blocked_users?)).to be(true)
      expect(policy_for(other, as: account).apply(:view_blocked_users?)).to be(false)
    end
  end

  # The profile page and its popover card both gate on #show? — viewing must not
  # leak status/shared channels to accounts outside the viewer's shared rosters.
  describe "#show?" do
    it "allows viewing your own profile" do
      expect(policy_for(account, as: account).apply(:show?)).to be(true)
    end

    it "allows viewing the profile of an account you share an active channel with" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member)

      expect(policy_for(other, as: account).apply(:show?)).to be(true)
    end

    it "denies viewing the profile of an account with no shared channel" do
      expect(policy_for(other, as: account).apply(:show?)).to be(false)
    end

    it "denies when the only shared membership is banned" do
      channel = Channel.create!(name: "Shared", owner: account)
      channel.memberships.create!(account: account, display_name: "Me", role: :admin)
      channel.memberships.create!(account: other, display_name: "Them", role: :member, status: :banned)

      expect(policy_for(other, as: account).apply(:show?)).to be(false)
    end
  end
end
