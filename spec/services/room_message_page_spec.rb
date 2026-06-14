require "rails_helper"

RSpec.describe RoomMessagePage, type: :service do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(email: "author@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: author, display_name: "Channel Persona", role: :member)
  end

  it "keeps soft-deleted messages in the timeline (as tombstones), not filtered out" do
    kept_message    = room.messages.create!(author: author, body: "still here")
    deleted_message = room.messages.create!(author: author, body: "to be deleted")
    deleted_message.soft_delete!

    page = described_class.new(room: room).call

    expect(page.messages).to include(kept_message, deleted_message)
  end

  it "bounds the first page and reports a cursor for older history" do
    55.times { |i| room.messages.create!(author: author, body: "msg #{i}") }

    page = described_class.new(room: room).call

    expect(page.messages.size).to eq(RoomMessagePage::PAGE_SIZE)
    expect(page.has_more).to be(true)
    expect(page.before_id).to eq(page.messages.first.id)
  end

  describe "thread_new_ids (THREADS-3 per-viewer 'new replies' dot)" do
    let(:viewer) { Account.create!(email: "viewer@example.com", password: "password123") }

    before { channel.memberships.create!(account: viewer, display_name: "Viewer", role: :member) }

    # A reply + the denormalized root counters the CreateRoomMessage pipeline maintains
    # (raw create! doesn't bump them). last_reply_at is fixed in the past so the marker
    # comparison is deterministic.
    def thread(root_author:, last_reply_at: 1.minute.ago)
      root = room.messages.create!(author: root_author, body: "thread root")
      room.messages.create!(author: author, body: "reply", parent_message: root)
      root.update!(replies_count: 1, last_reply_at: last_reply_at)
      root
    end

    it "flags a root the viewer authored once it has replies (never peeked)" do
      root = thread(root_author: viewer)

      page = described_class.new(room: room, viewer: viewer).call

      expect(page.thread_new_ids).to include(root.id)
    end

    it "clears the flag once the viewer's marker is newer than the last reply" do
      root = thread(root_author: viewer, last_reply_at: 2.minutes.ago)
      ThreadRead.create!(account: viewer, root_message: root, last_read_at: 1.minute.ago)

      page = described_class.new(room: room, viewer: viewer).call

      expect(page.thread_new_ids).not_to include(root.id)
    end

    it "does not flag a thread the viewer neither authored nor opened (no noise)" do
      root = thread(root_author: author)

      page = described_class.new(room: room, viewer: viewer).call

      expect(page.thread_new_ids).not_to include(root.id)
    end
  end

  describe "around_id (deep link into history)" do
    it "loads the window ending at the target (target is newest in the page) with older context" do
      messages = Array.new(10) { |i| room.messages.create!(author: author, body: "msg #{i}") }
      target = messages[3]

      page = described_class.new(room: room, around_id: target.id).call

      expect(page.messages.last).to eq(target)                 # target sits at the bottom
      expect(page.messages).to include(messages[2], messages[1]) # older context loaded
      expect(page.messages).not_to include(messages[4], messages[9]) # newer NOT in window
      expect(page.anchor_dom_id).to eq("message_#{target.id}")
    end

    it "reports has_newer when newer messages exist past the anchor, false at the newest" do
      messages = Array.new(5) { |i| room.messages.create!(author: author, body: "msg #{i}") }

      expect(described_class.new(room: room, around_id: messages[1].id).call.has_newer).to be(true)
      expect(described_class.new(room: room, around_id: messages.last.id).call.has_newer).to be(false)
    end

    it "falls back to the newest window when the id is unknown or not in this room" do
      other_room = channel.rooms.create!(name: "Other")
      foreign = other_room.messages.create!(author: author, body: "elsewhere")
      mine = room.messages.create!(author: author, body: "here")

      page = described_class.new(room: room, around_id: foreign.id).call

      expect(page.anchor_dom_id).to be_nil
      expect(page.has_newer).to be(false)
      expect(page.messages).to eq([ mine ])
    end
  end

  it "resolves author names from Membership#display_name, not Account#account_name" do
    author.update!(account_name: "globalhandle")
    message = room.messages.create!(author: author, body: "hi")

    page = described_class.new(room: room).call

    expect(page.author_names[message.author_id]).to eq("Channel Persona")
  end

  describe "thread replies excluded from the main stream (THREADS-1)" do
    it "shows only root messages, never thread replies" do
      root  = room.messages.create!(author: author, body: "root")
      reply = room.messages.create!(author: author, body: "reply", parent_message: root)

      page = described_class.new(room: room).call

      expect(page.messages).to include(root)
      expect(page.messages).not_to include(reply)
    end

    it "ignores a newer reply when computing has_newer for a deep link" do
      root = room.messages.create!(author: author, body: "root")
      # A reply created AFTER the deep-link target must not trip 'Jump to latest'.
      room.messages.create!(author: author, body: "later reply", parent_message: root)

      page = described_class.new(room: room, around_id: root.id).call

      expect(page.has_newer).to be(false)
    end

    it "excludes replies from the deep-link (<= target) window too" do
      root  = room.messages.create!(author: author, body: "root")
      reply = room.messages.create!(author: author, body: "reply", parent_message: root)

      page = described_class.new(room: room, around_id: root.id).call

      expect(page.messages).to eq([ root ])
      expect(page.messages).not_to include(reply)
    end
  end
end
