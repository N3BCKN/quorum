require "rails_helper"

RSpec.describe RoomRead, type: :model do
  let(:owner)      { Account.create!(email: "owner@example.com", password: "password123") }
  let(:account)    { Account.create!(email: "member@example.com", password: "password123") }
  let(:channel)    { Channel.create!(name: "General", owner: owner) }
  let(:membership) { channel.memberships.create!(account: account, display_name: "Member") }
  let(:room)       { channel.rooms.create!(name: "Open") }

  it "is valid with a membership and room" do
    expect(RoomRead.new(membership: membership, room: room)).to be_valid
  end

  it "requires a membership and room" do
    read = RoomRead.new
    expect(read).not_to be_valid
    expect(read.errors[:membership]).to be_present
    expect(read.errors[:room]).to be_present
  end

  it "enforces one read cursor per (membership, room)" do
    RoomRead.create!(membership: membership, room: room, last_read_message_id: 5)
    dup = RoomRead.new(membership: membership, room: room)
    expect(dup).not_to be_valid
    expect(dup.errors[:room_id]).to be_present
  end
end
