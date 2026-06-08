require "rails_helper"

RSpec.describe ConversationPolicy, type: :policy do
  let(:alice)    { Account.create!(email: "alice@example.com", password: "password123") }
  let(:bob)      { Account.create!(email: "bob@example.com", password: "password123") }
  let(:outsider) { Account.create!(email: "outsider@example.com", password: "password123") }

  let(:conversation) do
    FindOrCreateDirectConversation.new(account: alice, other: bob).tap(&:call).conversation
  end

  def policy_for(account, record)
    described_class.new(record, account: account)
  end

  describe "#show? (participant-only read)" do
    it "allows each participant" do
      expect(policy_for(alice, conversation).apply(:show?)).to be(true)
      expect(policy_for(bob, conversation).apply(:show?)).to be(true)
    end

    it "denies a non-participant" do
      expect(policy_for(outsider, conversation).apply(:show?)).to be(false)
    end
  end

  describe "participant-only WRITE (via MessagePolicy delegation to #show?)" do
    def message_by(account)
      conversation.messages.new(author: account, body: "hi")
    end

    it "allows a participant to create a message" do
      expect(MessagePolicy.new(message_by(alice), account: alice).apply(:create?)).to be(true)
    end

    it "denies a non-participant from creating a message" do
      expect(MessagePolicy.new(message_by(outsider), account: outsider).apply(:create?)).to be(false)
    end
  end

  describe "relation_scope (the account's conversation list)" do
    before { conversation } # materialize alice⇄bob

    def scoped_for(account)
      described_class.new(nil, account: account)
                     .apply_scope(Conversation.all, type: :active_record_relation)
    end

    it "lists a conversation only for its participants" do
      expect(scoped_for(alice)).to contain_exactly(conversation)
      expect(scoped_for(bob)).to contain_exactly(conversation)
    end

    it "lists nothing for a non-participant" do
      expect(scoped_for(outsider)).to be_empty
    end
  end
end
