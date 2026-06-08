require "rails_helper"

RSpec.describe MarkReadJob, type: :job do
  before { Rails.application.config.x.unread_redis.with(&:flushdb) }

  let(:author)    { Account.create!(email: "author@example.com", password: "password123") }
  let(:recipient) { Account.create!(email: "rcpt@example.com", password: "password123") }
  let(:channel)   { Channel.create!(name: "General", owner: author) }
  let(:room)      { channel.rooms.create!(name: "Open") }
  let!(:membership) { channel.memberships.create!(account: recipient, display_name: "Bob") }

  before { channel.memberships.create!(account: author, display_name: "Author", role: :admin) }

  def unread(account, scope) = Unread.read(account.id, [ scope ])[scope]

  describe "Room" do
    it "zeroes the counter and advances the cursor to the latest message on entry" do
      FanOutUnreadJob.perform_now(room.messages.create!(author: author, body: "one").id)
      message = room.messages.create!(author: author, body: "two")
      FanOutUnreadJob.perform_now(message.id)
      expect(unread(recipient, Unread.room_scope(room.id))[:count]).to eq(2)

      described_class.perform_now(recipient.id, "Room", room.id)

      expect(unread(recipient, Unread.room_scope(room.id))[:count]).to eq(0)
      read = RoomRead.find_by(membership: membership, room: room)
      expect(read.last_read_message_id).to eq(message.id)
    end

    it "is idempotent — a second entry does not move the cursor or error" do
      message = room.messages.create!(author: author, body: "hi")

      described_class.perform_now(recipient.id, "Room", room.id)
      first = RoomRead.find_by(membership: membership, room: room).last_read_message_id

      expect { described_class.perform_now(recipient.id, "Room", room.id) }.not_to raise_error
      expect(RoomRead.find_by(membership: membership, room: room).last_read_message_id).to eq(first)
      expect(first).to eq(message.id)
    end

    it "does nothing for an account without channel access" do
      stranger = Account.create!(email: "stranger@example.com", password: "password123")
      expect { described_class.perform_now(stranger.id, "Room", room.id) }.not_to raise_error
      expect(RoomRead.where(room: room).count).to eq(0)
    end

    it "does not mark a restricted room read for a member whose rank is too low" do
      restricted = channel.rooms.create!(name: "Secret", min_role: :moderator)
      scope = Unread.room_scope(restricted.id)
      Unread.bump(recipient.id, scope, 999, mentioned: false) # recipient is a plain member

      described_class.perform_now(recipient.id, "Room", restricted.id)

      expect(RoomRead.where(room: restricted).count).to eq(0)         # no cursor written
      expect(Unread.read(recipient.id, [ scope ])[scope][:count]).to eq(1) # counter untouched
    end
  end

  describe "Conversation" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: author, other: recipient).tap(&:call).conversation
    end

    it "zeroes the counter and advances the participant cursor" do
      message = conversation.messages.create!(author: author, body: "dm")
      FanOutUnreadJob.perform_now(message.id)
      expect(unread(recipient, Unread.conv_scope(conversation.id))[:count]).to eq(1)

      described_class.perform_now(recipient.id, "Conversation", conversation.id)

      expect(unread(recipient, Unread.conv_scope(conversation.id))[:count]).to eq(0)
      participant = conversation.conversation_participants.find_by(account: recipient)
      expect(participant.last_read_message_id).to eq(message.id)
    end
  end
end
