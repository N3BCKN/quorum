require "rails_helper"

RSpec.describe ChannelPolicy, type: :policy do
  let(:owner)      { Account.create!(email: "owner@example.com", password: "password123") }
  let(:admin)      { Account.create!(email: "admin@example.com", password: "password123") }
  let(:moderator)  { Account.create!(email: "mod@example.com", password: "password123") }
  let(:member)     { Account.create!(email: "member@example.com", password: "password123") }
  let(:outsider)   { Account.create!(email: "outsider@example.com", password: "password123") }
  let(:channel)    { Channel.create!(name: "General", owner: owner) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
    channel.memberships.create!(account: moderator, display_name: "Mod", role: :moderator)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  def policy_for(account)
    described_class.new(channel, account: account)
  end

  # Normal settings (avatar/description/visibility) — owner OR channel admin.
  %i[manage? update?].each do |rule|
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

  # Danger zone — OWNER-ONLY. A non-owner admin and a moderator must be denied.
  describe "danger-zone (owner-only) operations" do
    %i[rename? archive?].each do |rule|
      describe "##{rule}" do
        it "allows the owner" do
          expect(policy_for(owner).apply(rule)).to be(true)
        end

        it "denies a non-owner admin" do
          expect(policy_for(admin).apply(rule)).to be(false)
        end

        it "denies a moderator and a plain member" do
          expect(policy_for(moderator).apply(rule)).to be(false)
          expect(policy_for(member).apply(rule)).to be(false)
        end

        it "denies a non-member" do
          expect(policy_for(outsider).apply(rule)).to be(false)
        end
      end
    end

    describe "#archive? / #unarchive? track the archived state" do
      it "allows archive? only when active, unarchive? only when archived" do
        expect(policy_for(owner).apply(:archive?)).to be(true)
        expect(policy_for(owner).apply(:unarchive?)).to be(false)

        channel.update!(archived_at: Time.current)
        expect(policy_for(owner).apply(:archive?)).to be(false)
        expect(policy_for(owner).apply(:unarchive?)).to be(true)
      end

      it "denies unarchive? to a non-owner admin even when archived" do
        channel.update!(archived_at: Time.current)
        expect(policy_for(admin).apply(:unarchive?)).to be(false)
      end
    end

    describe "#destroy? (hard delete disabled this phase)" do
      it "is denied for everyone, including the owner" do
        expect(policy_for(owner).apply(:destroy?)).to be(false)
        expect(policy_for(admin).apply(:destroy?)).to be(false)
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

    it "still allows the owner to reach an archived channel (direct-URL restore path)" do
      channel.update!(archived_at: Time.current)
      expect(policy_for(owner).apply(:show?)).to be(true)
    end
  end

  describe "relation_scope (active lists exclude archived)" do
    let!(:archived) { Channel.create!(name: "Old", owner: owner).tap { |c| c.update!(archived_at: Time.current) } }

    def scoped_for(account)
      described_class.new(nil, account: account)
                     .apply_scope(Channel.all, type: :active_record_relation)
    end

    it "hides an archived channel from a member while keeping active ones" do
      channel # materialize the active channel
      expect(scoped_for(member)).to include(channel)
      expect(scoped_for(member)).not_to include(archived)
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
