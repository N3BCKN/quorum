require "rails_helper"

RSpec.describe SavedMessage, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:saver)   { Account.create!(email: "saver@example.com", password: "password123") }
  let(:other)   { Account.create!(email: "other@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:message) { room.messages.create!(author: owner, body: "hi") }

  it "belongs to the saving account and the message" do
    saved = SavedMessage.create!(account: saver, message: message)
    expect(saved.account).to eq(saver)
    expect(saved.message).to eq(message)
  end

  describe "uniqueness (a message is saved at most once per account)" do
    it "enforces (account_id, message_id) uniqueness at the database level" do
      SavedMessage.create!(account: saver, message: message)
      dup = SavedMessage.new(account: saver, message: message)

      expect { dup.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "lets a DIFFERENT account save the same message" do
      SavedMessage.create!(account: saver, message: message)
      expect(SavedMessage.new(account: other, message: message)).to be_valid
    end
  end

  describe ".for_account" do
    it "returns only that account's saves, newest-first" do
      older = SavedMessage.create!(account: saver, message: message, created_at: 2.days.ago)
      newer = SavedMessage.create!(account: saver, message: room.messages.create!(author: owner, body: "yo"))
      SavedMessage.create!(account: other, message: message) # another account's save

      expect(SavedMessage.for_account(saver).to_a).to eq([ newer, older ])
    end
  end
end
