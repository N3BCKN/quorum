require "rails_helper"

RSpec.describe RoomChannel, type: :channel do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:member)  { Account.create!(email: "member@example.com", password: "password123") }
  let(:banned)  { Account.create!(email: "banned@example.com", password: "password123") }
  let(:outsider) { Account.create!(email: "outsider@example.com", password: "password123") }
  let(:plain)   { Account.create!(email: "plain@example.com", password: "password123") }

  let(:channel)   { Channel.create!(name: "General", owner: owner) }
  let(:open_room) { channel.rooms.create!(name: "Open") }                 # min_role nil
  let(:mod_room)  { channel.rooms.create!(name: "Mods", min_role: :moderator) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member, status: :active)
    channel.memberships.create!(account: banned, display_name: "Banned", role: :member, status: :banned)
    channel.memberships.create!(account: plain, display_name: "Plain", role: :member)
  end

  it "lets an active member subscribe to the room's stream" do
    stub_connection(current_account: member)
    subscribe(room_id: open_room.id)

    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_from("room:#{open_room.id}")
  end

  it "rejects a non-member" do
    stub_connection(current_account: outsider)
    subscribe(room_id: open_room.id)

    expect(subscription).to be_rejected
  end

  it "rejects a banned member" do
    stub_connection(current_account: banned)
    subscribe(room_id: open_room.id)

    expect(subscription).to be_rejected
  end

  it "rejects a member whose rank is below the room's min_role" do
    stub_connection(current_account: plain)
    subscribe(room_id: mod_room.id)

    expect(subscription).to be_rejected
  end

  it "rejects a subscription to a non-existent room" do
    stub_connection(current_account: member)
    subscribe(room_id: 0)

    expect(subscription).to be_rejected
  end
end
