require "rails_helper"

# SavedMessagesList is privacy- and access-critical: it must surface ONLY the
# viewer's own saves, and ONLY messages the viewer can still read (Message.searchable_by).
RSpec.describe SavedMessagesList, type: :service do
  let(:owner)  { Account.create!(email: "owner@example.com", password: "password123", account_name: "owner") }
  let(:viewer) { Account.create!(email: "viewer@example.com", password: "password123", account_name: "viewer") }
  let(:other)  { Account.create!(email: "other@example.com", password: "password123", account_name: "other") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:open_room) { channel.rooms.create!(name: "Open") }
  let(:mod_room)  { channel.rooms.create!(name: "Mods", min_role: :moderator) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner Persona", role: :admin)
    @viewer_membership = channel.memberships.create!(account: viewer, display_name: "Viewer Persona", role: :member)
  end

  def save_for(account, message)
    SavedMessage.create!(account: account, message: message)
  end

  it "returns the viewer's saved room message with the author's per-channel display_name" do
    message = open_room.messages.create!(author: owner, body: "hello")
    save_for(viewer, message)

    rows = described_class.new(viewer: viewer).call.rows

    expect(rows.map { |r| r.message }).to eq([ message ])
    expect(rows.first.display_name).to eq("Owner Persona") # per-channel, not account_name
  end

  it "labels a saved room message with its '#channel › room' breadcrumb" do
    message = open_room.messages.create!(author: owner, body: "hello")
    save_for(viewer, message)

    expect(described_class.new(viewer: viewer).call.rows.first.context_label).to eq("#General › Open")
  end

  it "shows ONLY the viewer's own saves (never another account's)" do
    message = open_room.messages.create!(author: owner, body: "hello")
    save_for(other, message) # someone else saved it

    expect(described_class.new(viewer: viewer).call.rows).to be_empty
  end

  it "excludes a saved message in a room the viewer can no longer read (rank below min_role)" do
    restricted = mod_room.messages.create!(author: owner, body: "secret")
    save_for(viewer, restricted) # saved row exists, but viewer is only a member

    expect(described_class.new(viewer: viewer).call.rows).to be_empty
  end

  it "excludes a saved message after the viewer is banned from the channel" do
    message = open_room.messages.create!(author: owner, body: "hello")
    save_for(viewer, message)
    @viewer_membership.update!(status: :banned)

    expect(described_class.new(viewer: viewer).call.rows).to be_empty
  end

  it "excludes a soft-deleted saved message (tombstones don't belong in Saved)" do
    message = open_room.messages.create!(author: owner, body: "hello")
    save_for(viewer, message)
    message.soft_delete!

    expect(described_class.new(viewer: viewer).call.rows).to be_empty
  end

  context "saved DM message" do
    let(:conversation) do
      convo = Conversation.create!(kind: :group)
      convo.conversation_participants.create!(account: viewer)
      convo.conversation_participants.create!(account: owner)
      convo
    end

    it "is included for a participant, with the global account_name as display_name" do
      dm = conversation.messages.create!(author: owner, body: "dm hi")
      save_for(viewer, dm)

      rows = described_class.new(viewer: viewer).call.rows
      expect(rows.map(&:message)).to eq([ dm ])
      expect(rows.first.display_name).to eq("owner") # account_name (DMs have no per-channel identity)
      expect(rows.first.context_label).to eq("Group conversation") # DM title (group fixture)
    end

    it "is excluded once the viewer is no longer a participant" do
      dm = conversation.messages.create!(author: owner, body: "dm hi")
      save_for(viewer, dm)
      conversation.conversation_participants.find_by(account: viewer).destroy

      expect(described_class.new(viewer: viewer).call.rows).to be_empty
    end
  end
end
