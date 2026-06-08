require "rails_helper"

RSpec.describe BroadcastConversationMessageJob, type: :job do
  let(:alice) { Account.create!(email: "alice@example.com", password: "password123") }
  let(:bob)   { Account.create!(email: "bob@example.com", password: "password123") }

  let(:conversation) do
    FindOrCreateDirectConversation.new(account: alice, other: bob).tap(&:call).conversation
  end

  it "broadcasts the message to its conversation's stream" do
    message = conversation.messages.create!(author: alice, body: "hi bob")

    expect {
      described_class.perform_now(message.id)
    }.to have_broadcasted_to("conversation:#{conversation.id}")
  end

  it "is a no-op for a non-Conversation messageable" do
    owner   = Account.create!(email: "owner@example.com", password: "password123")
    channel = Channel.create!(name: "General", owner: owner)
    room    = channel.rooms.create!(name: "Open")
    message = room.messages.create!(author: owner, body: "in a room")

    expect {
      described_class.perform_now(message.id)
    }.not_to have_broadcasted_to("conversation:#{room.id}")
  end

  it "is a no-op for a deleted message" do
    expect {
      described_class.perform_now(0)
    }.not_to have_broadcasted_to("conversation:#{conversation.id}")
  end
end
