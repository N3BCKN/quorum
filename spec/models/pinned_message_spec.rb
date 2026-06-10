require "rails_helper"

RSpec.describe PinnedMessage, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(email: "author@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:message) { room.messages.create!(author: author, body: "hi") }

  it "belongs to its message and the account that pinned it" do
    pin = PinnedMessage.create!(message: message, pinned_by: owner)
    expect(pin.message).to eq(message)
    expect(pin.pinned_by).to eq(owner)
    expect(message.reload.pin).to eq(pin)
    expect(message.pinned?).to be(true)
  end

  describe "one shared pin per message (unique index)" do
    it "enforces a single pin per message at the database level" do
      PinnedMessage.create!(message: message, pinned_by: owner)
      dup = PinnedMessage.new(message: message, pinned_by: author)

      expect { dup.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  it "is removed when its message is destroyed (dependent: :destroy)" do
    PinnedMessage.create!(message: message, pinned_by: owner)
    expect { message.destroy }.to change(PinnedMessage, :count).by(-1)
  end
end
