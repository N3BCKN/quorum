require "rails_helper"

RSpec.describe Room, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }

  describe "validations" do
    it "is valid with a name (slug auto-generated)" do
      room = channel.rooms.new(name: "Planning")
      expect(room).to be_valid
      room.save!
      expect(room.slug).to eq("planning")
    end

    it "requires a name" do
      room = channel.rooms.new(name: "")
      expect(room).not_to be_valid
      expect(room.errors[:name]).to be_present
    end

    # Slug is auto-derived on create, so format/uniqueness are exercised on update
    # (where generate_slug no longer runs) — these guard against a bad manual slug.
    it "rejects a malformed slug on update" do
      room = channel.rooms.create!(name: "Planning")
      room.slug = "Not Valid!"
      expect(room).not_to be_valid
      expect(room.errors[:slug]).to be_present
    end

    it "enforces slug uniqueness within a channel" do
      channel.rooms.create!(name: "Planning")
      other = channel.rooms.create!(name: "Roadmap")
      other.slug = "planning"
      expect(other).not_to be_valid
      expect(other.errors[:slug]).to be_present
    end

    it "de-duplicates auto-generated slugs within a channel" do
      first = channel.rooms.create!(name: "Planning")
      second = channel.rooms.create!(name: "Planning")
      expect(first.slug).to eq("planning")
      expect(second.slug).to eq("planning-1")
    end

    it "allows the same slug in a different channel" do
      other = Channel.create!(name: "Other", owner: owner)
      channel.rooms.create!(name: "Planning")
      room = other.rooms.new(name: "Planning", slug: "planning")
      expect(room).to be_valid
    end

    it "allows a nil min_role (open room)" do
      room = channel.rooms.create!(name: "Open")
      expect(room.min_role).to be_nil
    end
  end

  describe "#to_param" do
    it "returns the slug so URLs address the room by slug, not the id" do
      room = channel.rooms.create!(name: "Planning")
      expect(room.to_param).to eq("planning")
      expect(room.to_param).not_to eq(room.id.to_s)
    end
  end

  describe "#assign_position" do
    it "appends each new room after the last within the channel" do
      a = channel.rooms.create!(name: "A")
      b = channel.rooms.create!(name: "B")
      expect([ a.position, b.position ]).to eq([ 0, 1 ])
    end
  end
end
