require "rails_helper"

# ResolveMentionScope decides a message's COLLECTIVE mention scope (@everyone / @here)
# and persists it — with NO per-person Mention rows (the whole point: a single flag
# fans out to every recipient, so a big channel doesn't pay a row-per-member cost).
# Authorization for @everyone arrives as `can_everyone` (the RoomPolicy result), so an
# unauthorized @everyone is silently downgraded — never an inline rank check here.
RSpec.describe ResolveMentionScope do
  let(:author)  { Account.create!(email: "author@example.com", password: "password123", account_name: "author") }
  let(:bob)     { Account.create!(email: "bob@example.com", password: "password123", account_name: "bob") }
  let(:channel) { Channel.create!(name: "General", owner: author) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: author, display_name: "Author", role: :admin)
    channel.memberships.create!(account: bob, display_name: "Bob", role: :member)
  end

  describe "@everyone (channel scope)" do
    it "resolves to :channel only when the author may fire it" do
      message = room.messages.create!(author: author, body: "ship it @everyone")

      expect(described_class.call(message, can_everyone: true)).to eq(:channel)
      expect(message.reload).to be_mention_scope_channel
    end

    it "is silently downgraded to :none for someone not authorized (a plain member)" do
      message = room.messages.create!(author: bob, body: "hey @everyone")

      expect(described_class.call(message, can_everyone: false)).to eq(:none)
      expect(message.reload).to be_mention_scope_none
    end
  end

  describe "@here (room scope)" do
    it "resolves to :room for any author (gated upstream by RoomPolicy#show?)" do
      message = room.messages.create!(author: bob, body: "standup now @here")

      expect(described_class.call(message, can_everyone: false)).to eq(:room)
      expect(message.reload).to be_mention_scope_room
    end
  end

  it "lets @everyone outrank @here when both are present and authorized" do
    message = room.messages.create!(author: author, body: "@here no wait @everyone")

    expect(described_class.call(message, can_everyone: true)).to eq(:channel)
  end

  it "resolves to :none when there is no collective token" do
    message = room.messages.create!(author: author, body: "just @bob really")

    expect(described_class.call(message, can_everyone: true)).to eq(:none)
  end

  it "never matches a collective token embedded in a longer word" do
    message = room.messages.create!(author: author, body: "email me @everyones.list please")

    expect(described_class.call(message, can_everyone: true)).to eq(:none)
  end

  it "creates NO per-person Mention rows (the flag is the only source)" do
    message = room.messages.create!(author: author, body: "@everyone")

    expect { described_class.call(message, can_everyone: true) }
      .not_to change(Mention, :count)
  end

  describe "direct messages (no collective mentions)" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: author, other: bob).tap(&:call).conversation
    end

    it "always resolves to :none, even with @everyone and can_everyone true" do
      message = conversation.messages.create!(author: author, body: "@everyone @here")

      expect(described_class.call(message, can_everyone: true)).to eq(:none)
      expect(message.reload).to be_mention_scope_none
    end
  end
end
