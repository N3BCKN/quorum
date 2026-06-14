require "rails_helper"

RSpec.describe NavUnread do
  # Cold Redis (transactional fixtures roll back PG, not Redis) forces the DB backfill
  # path — exactly where the THREADS-3 invariant must hold: the cold-key COUNT must match
  # the hot-path guard in FanOutUnreadJob, which skips thread replies.
  before { Rails.application.config.x.unread_redis.with(&:flushdb) }

  let(:owner)     { Account.create!(email: "owner@example.com", password: "password123", account_name: "owner") }
  let(:account)   { Account.create!(email: "member@example.com", password: "password123", account_name: "member") }
  let(:channel)   { Channel.create!(name: "General", owner: owner) }
  let(:room)      { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: account, display_name: "Member")
  end

  it "backfills the room unread count from roots only, never thread replies" do
    root = room.messages.create!(author: owner, body: "root one")
    room.messages.create!(author: owner, body: "reply", parent_message: root)
    room.messages.create!(author: owner, body: "root two") # a second root

    summary = described_class.build(account: account, channels: [ channel ], rooms: [ room ])

    # Two roots are unread; the reply must NOT inflate the count.
    expect(summary.room(room.id)[:count]).to eq(2)
  end
end
