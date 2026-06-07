require "rails_helper"

RSpec.describe AccountPolicy, type: :policy do
  let(:account) { Account.create!(email: "me@example.com", password: "password123") }
  let(:other)   { Account.create!(email: "other@example.com", password: "password123") }

  def policy_for(record, as:)
    described_class.new(record, account: as)
  end

  %i[update_profile? update_password? update_notifications? manage_identities?].each do |rule|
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
end
