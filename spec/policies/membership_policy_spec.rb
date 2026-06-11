require "rails_helper"

RSpec.describe MembershipPolicy, type: :policy do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:account) { Account.create!(email: "member@example.com", password: "password123") }
  let(:other)   { Account.create!(email: "other@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:membership) { channel.memberships.create!(account: account, display_name: "Mem") }

  describe "#update?" do
    it "allows the owner of an active membership to edit it" do
      expect(described_class.new(membership, account: account).apply(:update?)).to be(true)
    end

    it "denies a different account (IDOR)" do
      expect(described_class.new(membership, account: other).apply(:update?)).to be(false)
    end

    it "denies editing a banned membership" do
      membership.update!(status: :banned)
      expect(described_class.new(membership, account: account).apply(:update?)).to be(false)
    end
  end

  describe "#favorite?" do
    it "allows favoriting one's own active membership" do
      expect(described_class.new(membership, account: account).apply(:favorite?)).to be(true)
    end

    it "denies favoriting another account's membership (IDOR)" do
      expect(described_class.new(membership, account: other).apply(:favorite?)).to be(false)
    end

    it "denies a banned membership" do
      membership.update!(status: :banned)
      expect(described_class.new(membership, account: account).apply(:favorite?)).to be(false)
    end
  end

  describe "#destroy? (leave channel)" do
    it "allows a plain member to leave their own active membership" do
      expect(described_class.new(membership, account: account).apply(:destroy?)).to be(true)
    end

    it "denies leaving another account's membership (IDOR)" do
      expect(described_class.new(membership, account: other).apply(:destroy?)).to be(false)
    end

    it "forbids the channel owner from leaving (must archive instead)" do
      owner_membership = channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
      expect(described_class.new(owner_membership, account: owner).apply(:destroy?)).to be(false)
    end
  end

  # Admin actions: rank changes and ban/unban. Actors:
  #   owner  — the channel owner (also an admin membership)
  #   admin  — a non-owner channel admin
  #   member — a plain member (no privileges)
  # Targets are separate accounts so we can test owner/self protection.
  describe "admin actions" do
    let(:admin)        { Account.create!(email: "admin@example.com", password: "password123") }
    let(:peer_admin)   { Account.create!(email: "peer@example.com", password: "password123") }
    let(:plain_member) { Account.create!(email: "pm@example.com", password: "password123") }

    let!(:owner_membership)      { channel.memberships.create!(account: owner, display_name: "Owner", role: :admin) }
    let!(:admin_membership)      { channel.memberships.create!(account: admin, display_name: "Admin", role: :admin) }
    let!(:peer_admin_membership) { channel.memberships.create!(account: peer_admin, display_name: "Peer", role: :admin) }
    let!(:target_membership)     { channel.memberships.create!(account: plain_member, display_name: "Target", role: :member) }

    def policy(record, actor)
      described_class.new(record, account: actor)
    end

    describe "#change_role?" do
      it "lets the owner promote a member to admin" do
        target_membership.role = :admin
        expect(policy(target_membership, owner).apply(:change_role?)).to be(true)
      end

      it "lets a non-owner admin promote a member to moderator (below own level)" do
        target_membership.role = :moderator
        expect(policy(target_membership, admin).apply(:change_role?)).to be(true)
      end

      it "forbids a non-owner admin from minting another admin (only owner may)" do
        target_membership.role = :admin
        expect(policy(target_membership, admin).apply(:change_role?)).to be(false)
      end

      it "forbids changing the owner's role" do
        owner_membership.role = :member
        expect(policy(owner_membership, owner).apply(:change_role?)).to be(false)
        expect(policy(owner_membership, admin).apply(:change_role?)).to be(false)
      end

      it "forbids changing one's own role (self-protection)" do
        admin_membership.role = :member
        expect(policy(admin_membership, admin).apply(:change_role?)).to be(false)
      end

      it "denies a plain member" do
        target_membership.role = :moderator
        expect(policy(target_membership, plain_member).apply(:change_role?)).to be(false)
      end

      it "forbids a non-owner admin from demoting a peer admin (H1)" do
        peer_admin_membership.role = :member
        expect(policy(peer_admin_membership, admin).apply(:change_role?)).to be(false)
      end

      it "lets the owner demote a (non-owner) admin" do
        peer_admin_membership.role = :member
        expect(policy(peer_admin_membership, owner).apply(:change_role?)).to be(true)
      end
    end

    describe "#ban?" do
      it "lets the owner ban a member" do
        expect(policy(target_membership, owner).apply(:ban?)).to be(true)
      end

      it "lets a non-owner admin ban a member" do
        expect(policy(target_membership, admin).apply(:ban?)).to be(true)
      end

      it "forbids banning the owner" do
        expect(policy(owner_membership, admin).apply(:ban?)).to be(false)
      end

      it "forbids banning oneself (self-protection)" do
        expect(policy(admin_membership, admin).apply(:ban?)).to be(false)
      end

      it "denies a plain member" do
        expect(policy(target_membership, plain_member).apply(:ban?)).to be(false)
      end

      it "forbids a non-owner admin from banning a peer admin (H1)" do
        expect(policy(peer_admin_membership, admin).apply(:ban?)).to be(false)
      end

      it "lets the owner ban a (non-owner) admin" do
        expect(policy(peer_admin_membership, owner).apply(:ban?)).to be(true)
      end
    end

    describe "#unban?" do
      before { target_membership.update!(status: :banned) }

      it "lets the owner unban a member" do
        expect(policy(target_membership, owner).apply(:unban?)).to be(true)
      end

      it "lets a non-owner admin unban a member" do
        expect(policy(target_membership, admin).apply(:unban?)).to be(true)
      end

      it "forbids targeting the owner row" do
        expect(policy(owner_membership, admin).apply(:unban?)).to be(false)
      end

      it "denies a plain member" do
        expect(policy(target_membership, plain_member).apply(:unban?)).to be(false)
      end

      it "forbids a non-owner admin from unbanning a peer admin (H1)" do
        peer_admin_membership.update!(status: :banned)
        expect(policy(peer_admin_membership, admin).apply(:unban?)).to be(false)
      end

      it "lets the owner unban a (non-owner) admin" do
        peer_admin_membership.update!(status: :banned)
        expect(policy(peer_admin_membership, owner).apply(:unban?)).to be(true)
      end
    end
  end
end
