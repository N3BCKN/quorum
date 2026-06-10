require "rails_helper"

# MessageRecipients is the single source of truth for "who is on the receiving
# end" — shared by ResolveMentions, FanOutUnreadJob and NotifyOfflineRecipientsJob.
# A block must drop the blocker from this list so a blocked author's @-pings,
# unread bumps and emails never reach them — while the message itself still hangs
# in the room (the room broadcast is untouched).
RSpec.describe MessageRecipients do
  let(:author) { Account.create!(email: "author@example.com", password: "password123", account_name: "author") }
  let(:bob)    { Account.create!(email: "bob@example.com", password: "password123", account_name: "bob") }
  let(:carol)  { Account.create!(email: "carol@example.com", password: "password123", account_name: "carol") }
  let(:channel) { Channel.create!(name: "General", owner: author) }
  let(:room) { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: author, display_name: "Author", role: :admin)
    channel.memberships.create!(account: bob, display_name: "Bob", role: :member)
    channel.memberships.create!(account: carol, display_name: "Carol", role: :member)
  end

  it "excludes a recipient who has blocked the author (room)" do
    Block.create!(blocker_account: bob, blocked_account: author)
    message = room.messages.create!(author: author, body: "hello")

    expect(described_class.for(message)).to contain_exactly(carol.id)
  end

  it "keeps recipients who have not blocked the author" do
    message = room.messages.create!(author: author, body: "hello")

    expect(described_class.for(message)).to contain_exactly(bob.id, carol.id)
  end

  it "is unaffected by a block in the OTHER direction (author blocked the recipient)" do
    Block.create!(blocker_account: author, blocked_account: bob)
    message = room.messages.create!(author: author, body: "hello")

    expect(described_class.for(message)).to contain_exactly(bob.id, carol.id)
  end

  it "drops the blocker from a conversation fan-out" do
    conversation = FindOrCreateDirectConversation.new(account: author, other: bob).tap(&:call).conversation
    Block.create!(blocker_account: bob, blocked_account: author)
    message = conversation.messages.create!(author: author, body: "hi")

    expect(described_class.for(message)).to be_empty
  end

  it "does not create a Mention for a blocker pinged by the author" do
    Block.create!(blocker_account: bob, blocked_account: author)
    message = room.messages.create!(author: author, body: "ping @bob and @carol")

    expect(ResolveMentions.call(message)).to contain_exactly(carol.id)
    expect(message.reload.mentions.map(&:account_id)).to contain_exactly(carol.id)
  end
end
