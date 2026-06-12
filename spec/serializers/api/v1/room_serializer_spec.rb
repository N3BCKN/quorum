require "rails_helper"

RSpec.describe Api::V1::RoomSerializer do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }

  it "exposes exactly the whitelisted keys" do
    room = channel.rooms.create!(name: "Open")
    expect(described_class.new(room).as_json.keys).to contain_exactly(:id, :name, :slug, :post_policy, :min_role)
  end

  it "renders post_policy as the enum label" do
    room = channel.rooms.create!(name: "Ann", post_policy: :restricted)
    expect(described_class.new(room).as_json[:post_policy]).to eq("restricted")
  end

  it "renders min_role as the enum label when gated" do
    room = channel.rooms.create!(name: "Mods", min_role: :moderator)
    expect(described_class.new(room).as_json[:min_role]).to eq("moderator")
  end

  it "renders min_role as nil when the room is open to all members" do
    room = channel.rooms.create!(name: "Open")
    expect(described_class.new(room).as_json[:min_role]).to be_nil
  end
end
