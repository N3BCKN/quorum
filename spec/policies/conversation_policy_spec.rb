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

  describe "#post? (block gate for an existing 1:1)" do
    it "allows both participants when no block exists" do
      expect(policy_for(alice, conversation).apply(:post?)).to be(true)
      expect(policy_for(bob, conversation).apply(:post?)).to be(true)
    end

    it "denies the blocked participant writing to the blocker" do
      # alice blocked bob → bob can't post into the 1:1; alice still can.
      Block.create!(blocker_account: alice, blocked_account: bob)

      expect(policy_for(bob, conversation).apply(:post?)).to be(false)
      expect(policy_for(alice, conversation).apply(:post?)).to be(true)
    end

    it "rejects the blocked author's message via MessagePolicy delegation" do
      Block.create!(blocker_account: alice, blocked_account: bob)
      message = conversation.messages.new(author: bob, body: "hi")

      expect(MessagePolicy.new(message, account: bob).apply(:create?)).to be(false)
    end

    it "does not restrict posting in a group conversation" do
      group = Conversation.create!(kind: :group)
      group.conversation_participants.create!(account: alice)
      group.conversation_participants.create!(account: bob)
      Block.create!(blocker_account: alice, blocked_account: bob)

      expect(policy_for(bob, group).apply(:post?)).to be(true)
    end

    it "still lets the blocked participant READ the conversation (they aren't told)" do
      Block.create!(blocker_account: alice, blocked_account: bob)

      expect(policy_for(bob, conversation).apply(:show?)).to be(true)
    end
  end

  describe "block-aware DM reactions / pins (MessagePolicy delegates to #post?)" do
    let(:message) { conversation.messages.create!(author: alice, body: "hi") }

    before { Block.create!(blocker_account: alice, blocked_account: bob) }

    it "denies the blocked user reacting to the blocker's DM message" do
      expect(MessagePolicy.new(message, account: bob).apply(:react?)).to be(false)
    end

    it "denies the blocked user pinning the blocker's DM message" do
      expect(MessagePolicy.new(message, account: bob).apply(:pin?)).to be(false)
    end

    it "still lets the blocker react/pin (block is one-directional)" do
      expect(MessagePolicy.new(message, account: alice).apply(:react?)).to be(true)
      expect(MessagePolicy.new(message, account: alice).apply(:pin?)).to be(true)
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
