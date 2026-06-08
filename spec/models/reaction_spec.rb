require "rails_helper"

RSpec.describe Reaction, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(email: "author@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:message) { room.messages.create!(author: author, body: "hi") }

  describe "uniqueness (one emoji per account per message)" do
    it "rejects the same emoji twice from the same account on the same message" do
      message.reactions.create!(account: author, emoji: "👍")
      dup = message.reactions.new(account: author, emoji: "👍")

      expect(dup).not_to be_valid
      expect(dup.errors[:account_id]).to be_present
    end

    it "allows the same account to add a DIFFERENT emoji" do
      message.reactions.create!(account: author, emoji: "👍")
      expect(message.reactions.new(account: author, emoji: "🎉")).to be_valid
    end

    it "allows a different account to add the SAME emoji" do
      message.reactions.create!(account: author, emoji: "👍")
      expect(message.reactions.new(account: owner, emoji: "👍")).to be_valid
    end

    it "enforces uniqueness at the database level too" do
      message.reactions.create!(account: author, emoji: "👍")
      dup = message.reactions.new(account: author, emoji: "👍")

      expect { dup.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "per-account-per-message cap" do
    it "rejects more than MAX_PER_MESSAGE_PER_ACCOUNT distinct emoji from one account" do
      Reaction::EMOJI.first(Reaction::MAX_PER_MESSAGE_PER_ACCOUNT).each do |e|
        message.reactions.create!(account: author, emoji: e)
      end

      over = message.reactions.new(account: author, emoji: Reaction::EMOJI[Reaction::MAX_PER_MESSAGE_PER_ACCOUNT])
      expect(over).not_to be_valid
      expect(over.errors[:base]).to be_present
    end

    it "does not count a different account's reactions against the cap" do
      Reaction::EMOJI.first(Reaction::MAX_PER_MESSAGE_PER_ACCOUNT).each do |e|
        message.reactions.create!(account: author, emoji: e)
      end

      expect(message.reactions.new(account: owner, emoji: Reaction::EMOJI.first)).to be_valid
    end
  end

  describe "emoji allowlist" do
    it "accepts an emoji from Reaction::EMOJI" do
      expect(message.reactions.new(account: author, emoji: Reaction::EMOJI.first)).to be_valid
    end

    it "rejects an emoji outside the curated set" do
      reaction = message.reactions.new(account: author, emoji: "🦄")
      expect(reaction).not_to be_valid
      expect(reaction.errors[:emoji]).to be_present
    end

    it "rejects a blank emoji" do
      expect(message.reactions.new(account: author, emoji: "")).not_to be_valid
    end
  end
end
