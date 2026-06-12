require "rails_helper"

RSpec.describe Membership, type: :model do
  let(:owner) { Account.create!(email: "owner@example.com", password: "password123") }
  let(:account) { Account.create!(email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }

  describe "validations" do
    it "is valid with account, channel and display_name" do
      membership = channel.memberships.new(account: account, display_name: "Mem")
      expect(membership).to be_valid
    end

    it "requires a display_name" do
      membership = channel.memberships.new(account: account)
      expect(membership).not_to be_valid
      expect(membership.errors[:display_name]).to be_present
    end

    it "enforces uniqueness of account within a channel" do
      channel.memberships.create!(account: account, display_name: "Mem")
      dup = channel.memberships.new(account: account, display_name: "Other")
      expect(dup).not_to be_valid
      expect(dup.errors[:account_id]).to be_present
    end

    it "allows the same account in a different channel" do
      channel.memberships.create!(account: account, display_name: "Mem")
      other_channel = Channel.create!(name: "Random", owner: owner)
      other = other_channel.memberships.new(account: account, display_name: "Mem")
      expect(other).to be_valid
    end
  end

  describe "associations" do
    it "belongs to an account and a channel" do
      expect(Membership.reflect_on_association(:account).macro).to eq(:belongs_to)
      expect(Membership.reflect_on_association(:channel).macro).to eq(:belongs_to)
    end
  end

  describe "favorites (per-user)" do
    let(:other) { Account.create!(email: "other@example.com", password: "password123") }

    it "#favorited? reflects favorited_at presence" do
      m = channel.memberships.create!(account: account, display_name: "Mem")
      expect(m.favorited?).to be(false)
      m.update!(favorited_at: Time.current)
      expect(m.favorited?).to be(true)
    end

    it ".favorited returns only flagged memberships" do
      fav = channel.memberships.create!(account: account, display_name: "Mem", favorited_at: Time.current)
      channel.memberships.create!(account: other, display_name: "Other")
      expect(channel.memberships.favorited).to contain_exactly(fav)
    end

    it "is per-user: favoriting one account's membership leaves another's untouched" do
      mine   = channel.memberships.create!(account: account, display_name: "Mem", favorited_at: Time.current)
      theirs = channel.memberships.create!(account: other, display_name: "Other")
      expect(mine.favorited?).to be(true)
      expect(theirs.reload.favorited?).to be(false)
    end
  end

  describe "welcome (per-user, one-time)" do
    it "#welcomed? reflects welcomed_at presence" do
      m = channel.memberships.create!(account: account, display_name: "Mem")
      expect(m.welcomed?).to be(false)
      m.update!(welcomed_at: Time.current)
      expect(m.welcomed?).to be(true)
    end
  end
end
