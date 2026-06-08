require "rails_helper"

# ResolveMentions is the security boundary for @-mentions: a handle only becomes a
# Mention when it points at an AUTHORIZED recipient of the message (a member who
# could receive it). It must never resolve a stranger, a banned member, a member
# whose rank can't enter a restricted room, or someone outside a conversation.
RSpec.describe ResolveMentions do
  let(:author) { Account.create!(email: "author@example.com", password: "password123", account_name: "author") }
  let(:bob)    { Account.create!(email: "bob@example.com", password: "password123", account_name: "bob") }
  let(:carol)  { Account.create!(email: "carol@example.com", password: "password123", account_name: "carol") }
  let(:channel) { Channel.create!(name: "General", owner: author) }

  def mentioned_accounts(message)
    message.reload.mentions.map(&:account)
  end

  describe "room messages" do
    let(:room) { channel.rooms.create!(name: "Open") }

    before do
      channel.memberships.create!(account: author, display_name: "Author", role: :admin)
      channel.memberships.create!(account: bob, display_name: "Bob", role: :member)
    end

    it "resolves a handle that points at an active member" do
      message = room.messages.create!(author: author, body: "hey @bob look")

      result = described_class.call(message)

      expect(result).to contain_exactly(bob.id)
      expect(mentioned_accounts(message)).to contain_exactly(bob)
    end

    it "ignores a handle for a non-member (no leak, no row)" do
      message = room.messages.create!(author: author, body: "hi @carol")

      expect(described_class.call(message)).to be_empty
      expect(mentioned_accounts(message)).to be_empty
    end

    it "ignores a banned member" do
      channel.memberships.find_by(account: bob).update!(status: :banned)
      message = room.messages.create!(author: author, body: "ping @bob")

      expect(described_class.call(message)).to be_empty
      expect(mentioned_accounts(message)).to be_empty
    end

    it "ignores a member whose rank can't enter a rank-restricted room" do
      restricted = channel.rooms.create!(name: "Mods", min_role: :moderator)
      # bob is a plain member; the author (admin) can post here.
      message = restricted.messages.create!(author: author, body: "secret @bob")

      expect(described_class.call(message)).to be_empty
      expect(mentioned_accounts(message)).to be_empty
    end

    it "does not resolve the author (no self-mention)" do
      message = room.messages.create!(author: author, body: "note to self @author")

      expect(described_class.call(message)).to be_empty
    end

    it "ignores an unknown handle" do
      message = room.messages.create!(author: author, body: "@nobody around?")

      expect(described_class.call(message)).to be_empty
    end

    it "is idempotent (a retry creates no duplicate rows)" do
      message = room.messages.create!(author: author, body: "@bob @bob")

      described_class.call(message)
      described_class.call(message)

      expect(message.reload.mentions.count).to eq(1)
    end
  end

  describe "conversation messages" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: author, other: bob).tap(&:call).conversation
    end

    it "resolves a handle for the other participant" do
      message = conversation.messages.create!(author: author, body: "hi @bob")

      expect(described_class.call(message)).to contain_exactly(bob.id)
    end

    it "ignores a handle for someone not in the conversation" do
      message = conversation.messages.create!(author: author, body: "hi @carol")

      expect(described_class.call(message)).to be_empty
    end
  end
end
