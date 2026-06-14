require "rails_helper"

RSpec.describe FanOutUnreadJob, type: :job do
  # Keep the shared unread Redis DB clean between examples (transactional fixtures
  # roll back PG, not Redis).
  before { Rails.application.config.x.unread_redis.with(&:flushdb) }

  let(:author)    { Account.create!(email: "author@example.com", password: "password123", account_name: "author") }
  let(:recipient) { Account.create!(email: "rcpt@example.com", password: "password123", account_name: "bob") }
  let(:channel)   { Channel.create!(name: "General", owner: author) }
  let(:room)      { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: author, display_name: "Author", role: :admin)
    channel.memberships.create!(account: recipient, display_name: "Bob")
  end

  def unread(account, scope) = Unread.read(account.id, [ scope ])[scope]

  describe "room message" do
    it "increments the recipient's counter, not the author's" do
      message = room.messages.create!(author: author, body: "hello room")

      described_class.perform_now(message.id)

      expect(unread(recipient, Unread.room_scope(room.id))[:count]).to eq(1)
      expect(unread(author, Unread.room_scope(room.id))[:count]).to eq(0)
    end

    it "separates a mention from general unread" do
      plain = room.messages.create!(author: author, body: "just chatting")
      described_class.perform_now(plain.id)

      after_plain = unread(recipient, Unread.room_scope(room.id))
      expect(after_plain[:count]).to eq(1)
      expect(after_plain[:mentions]).to eq(0)

      # The badge no longer parses @-handles itself; ResolveMentions persists the
      # Mention at send time (as the controller does) and the job reads it.
      mention = room.messages.create!(author: author, body: "ping @bob please")
      ResolveMentions.call(mention)
      described_class.perform_now(mention.id)

      after_mention = unread(recipient, Unread.room_scope(room.id))
      expect(after_mention[:count]).to eq(2)     # general unread still counts it
      expect(after_mention[:mentions]).to eq(1)  # and the mention is tracked apart
    end

    it "is idempotent on retry (seen guard)" do
      message = room.messages.create!(author: author, body: "hi")
      2.times { described_class.perform_now(message.id) }

      expect(unread(recipient, Unread.room_scope(room.id))[:count]).to eq(1)
    end

    # THREADS-3 invariant: a thread reply must NEVER touch the room's main unread —
    # it carries its own "new replies" signal instead. The cold-path twin of this guard
    # is NavUnread#backfill (see nav_unread excludes-replies spec).
    it "does NOT bump the room counter for a thread reply" do
      root = room.messages.create!(author: author, body: "thread root")
      reply = room.messages.create!(author: author, body: "a reply", parent_message: root)

      described_class.perform_now(reply.id)

      expect(unread(recipient, Unread.room_scope(room.id))[:count]).to eq(0)
    end

    describe "collective mentions (mention_scope, no per-person rows)" do
      it "flags every recipient as mentioned from the scope alone" do
        # No Mention row for the recipient — the channel scope is the only source.
        message = room.messages.create!(author: author, body: "@everyone ship it",
                                        mention_scope: :channel)
        described_class.perform_now(message.id)

        badge = unread(recipient, Unread.room_scope(room.id))
        expect(badge[:count]).to eq(1)
        expect(badge[:mentions]).to eq(1)
        expect(message.mentions).to be_empty # never materialized per person
      end

      it "limits @here to room readers — a member below min_role isn't badged" do
        restricted = channel.rooms.create!(name: "Mods", min_role: :moderator)
        # recipient is a plain member; only the author (admin) can read this room.
        message = restricted.messages.create!(author: author, body: "@here heads up",
                                              mention_scope: :room)
        described_class.perform_now(message.id)

        # Not a recipient of a room they can't enter → no badge at all (no leak).
        expect(unread(recipient, Unread.room_scope(restricted.id))[:count]).to eq(0)
      end
    end
  end

  describe "direct message" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: author, other: recipient).tap(&:call).conversation
    end

    it "increments the other participant, not the sender" do
      message = conversation.messages.create!(author: author, body: "dm hi")

      described_class.perform_now(message.id)

      expect(unread(recipient, Unread.conv_scope(conversation.id))[:count]).to eq(1)
      expect(unread(author, Unread.conv_scope(conversation.id))[:count]).to eq(0)
    end
  end
end
