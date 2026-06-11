require "rails_helper"

RSpec.describe RailChannels do
  let(:account) { Account.create!(email: "viewer@example.com", password: "password123") }
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }

  def join(name, favorited: false, joined_at: Time.current)
    channel = Channel.create!(name: name, owner: owner)
    channel.memberships.create!(account: account, display_name: "x", role: :member,
                                joined_at: joined_at, favorited_at: (Time.current if favorited))
    channel
  end

  it "caps the non-favorite recents at RECENT_LIMIT" do
    (RailChannels::RECENT_LIMIT + 5).times { |i| join("c#{i}", joined_at: i.hours.ago) }
    result = RailChannels.for(account)
    expect(result.size).to eq(RailChannels::RECENT_LIMIT)
    expect(result).to all(have_attributes(rail_favorited: false))
  end

  it "puts favorites first and adds them on top of the recent cap" do
    (RailChannels::RECENT_LIMIT + 2).times { |i| join("c#{i}", joined_at: i.hours.ago) }
    fav = join("starred", favorited: true)
    result = RailChannels.for(account)

    expect(result.first.id).to eq(fav.id)
    expect(result.first.rail_favorited).to be(true)
    # all favorites + RECENT_LIMIT recents
    expect(result.size).to eq(RailChannels::RECENT_LIMIT + 1)
  end

  it "orders recents most-recently-joined first" do
    old = join("old", joined_at: 3.days.ago)
    fresh = join("fresh", joined_at: 1.minute.ago)
    result = RailChannels.for(account).map(&:id)
    expect(result.index(fresh.id)).to be < result.index(old.id)
  end

  it "always includes the currently-open channel even if past the recent window" do
    (RailChannels::RECENT_LIMIT + 1).times { |i| join("c#{i}", joined_at: Time.current) }
    current = join("current", joined_at: 10.days.ago) # oldest -> would fall outside the cap
    result = RailChannels.for(account, current: current)
    expect(result.map(&:id)).to include(current.id)
  end

  it "excludes banned memberships" do
    active = join("active")
    banned = Channel.create!(name: "banned-ch", owner: owner)
    banned.memberships.create!(account: account, display_name: "x", status: :banned)
    result = RailChannels.for(account).map(&:id)
    expect(result).to include(active.id)
    expect(result).not_to include(banned.id)
  end
end
