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
end
