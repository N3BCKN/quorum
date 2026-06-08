require "rails_helper"

RSpec.describe EvictRoomBelowMinRoleJob, type: :job do
  before { Rails.application.config.x.unread_redis.with(&:flushdb) }

  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:member)  { Account.create!(email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member") # plain member
  end

  it "clears the unread counter for a member whose rank no longer clears the raised gate" do
    scope = Unread.room_scope(room.id)
    Unread.bump(member.id, scope, 10, mentioned: false)
    expect(Unread.read(member.id, [ scope ])[scope][:count]).to eq(1)

    room.update!(min_role: :moderator) # member (role member) no longer clears it
    described_class.perform_now(room.id)

    expect(Unread.read(member.id, [ scope ])[scope][:count]).to eq(0)
  end
end
