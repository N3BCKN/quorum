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

  it "resolves author names from Membership#display_name, not Account#account_name" do
    author.update!(account_name: "globalhandle")
    message = room.messages.create!(author: author, body: "hi")

    page = described_class.new(room: room).call

    expect(page.author_names[message.author_id]).to eq("Channel Persona")
  end
end
