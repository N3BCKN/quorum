require "rails_helper"

RSpec.describe ConversationChannel, type: :channel do
  let(:alice)    { Account.create!(email: "alice@example.com", password: "password123") }
  let(:bob)      { Account.create!(email: "bob@example.com", password: "password123") }
  let(:outsider) { Account.create!(email: "outsider@example.com", password: "password123") }

  let(:conversation) do
    FindOrCreateDirectConversation.new(account: alice, other: bob).tap(&:call).conversation
  end

  it "lets a participant subscribe to the conversation's stream" do
    stub_connection(current_account: alice)
    subscribe(conversation_id: conversation.id)

    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_from("conversation:#{conversation.id}")
  end

  it "rejects a non-participant" do
    stub_connection(current_account: outsider)
    subscribe(conversation_id: conversation.id)

    expect(subscription).to be_rejected
  end

  it "rejects a subscription to a non-existent conversation" do
    stub_connection(current_account: alice)
    subscribe(conversation_id: 0)

    expect(subscription).to be_rejected
  end
end
