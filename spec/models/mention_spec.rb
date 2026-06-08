require "rails_helper"

RSpec.describe Mention, type: :model do
  let(:author)    { Account.create!(email: "a@example.com", password: "password123", account_name: "author") }
  let(:mentioned) { Account.create!(email: "b@example.com", password: "password123", account_name: "bob") }
  let(:channel)   { Channel.create!(name: "General", owner: author) }
  let(:room)      { channel.rooms.create!(name: "Open") }
  let(:message)   { room.messages.create!(author: author, body: "ping @bob") }

  it "belongs to a message and an account" do
    mention = Mention.create!(message: message, account: mentioned)

    expect(mention.message).to eq(message)
    expect(mention.account).to eq(mentioned)
  end

  it "requires a message and an account" do
    expect(Mention.new).to be_invalid
  end

  it "is unique per (message, account)" do
    Mention.create!(message: message, account: mentioned)
    dup = Mention.new(message: message, account: mentioned)

    expect(dup).to be_invalid
    expect(dup.errors[:account_id]).to be_present
  end

  it "allows the same account mentioned across different messages" do
    other = room.messages.create!(author: author, body: "again @bob")
    Mention.create!(message: message, account: mentioned)

    expect(Mention.new(message: other, account: mentioned)).to be_valid
  end
end
