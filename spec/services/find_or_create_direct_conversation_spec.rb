require "rails_helper"

RSpec.describe FindOrCreateDirectConversation do
  let(:alice) { Account.create!(email: "alice@example.com", password: "password123") }
  let(:bob)   { Account.create!(email: "bob@example.com", password: "password123") }

  def call(account, other)
    described_class.new(account: account, other: other).tap(&:call)
  end

  it "creates exactly one direct conversation with both participants for a pair" do
    service = call(alice, bob)

    expect(service.conversation).to be_kind_direct
    expect(Conversation.count).to eq(1)
    expect(service.conversation.accounts).to contain_exactly(alice, bob)
  end

  it "dedups: a second call for the same pair (in either order) returns the SAME conversation" do
    first  = call(alice, bob).conversation
    second = call(bob, alice).conversation

    expect(second.id).to eq(first.id)
    expect(Conversation.count).to eq(1)
  end

  it "is race-safe: a concurrent create (RecordNotUnique) re-fetches the existing row" do
    existing = call(alice, bob).conversation

    # Simulate the race: only the pre-check find_by misses (later calls — including
    # the rescue's find_by!, which delegates to find_by — hit normally). The create!
    # then loses to the real unique index and must rescue + re-fetch the winner.
    calls = 0
    allow(Conversation).to receive(:find_by).and_wrap_original do |original, *args, **kwargs|
      calls += 1
      calls == 1 ? nil : original.call(*args, **kwargs)
    end

    service = described_class.new(account: alice, other: bob)

    expect(service.call).to be(true)
    expect(service.conversation.id).to eq(existing.id)
    expect(Conversation.count).to eq(1)
  end

  it "refuses a self-DM" do
    service = call(alice, alice)

    expect(service.call).to be(false)
    expect(service.error).to be_present
    expect(Conversation.count).to eq(0)
  end

  it "refuses a nil other" do
    service = call(alice, nil)

    expect(service.call).to be(false)
    expect(service.error).to be_present
    expect(Conversation.count).to eq(0)
  end

  it "refuses to open a DM when the target has blocked the initiator (defense-in-depth)" do
    Block.create!(blocker_account: bob, blocked_account: alice)
    service = call(alice, bob)

    expect(service.call).to be(false)
    expect(service.error).to be_present
    expect(Conversation.count).to eq(0)
  end

  it "still lets the blocker open a DM with the account they blocked (one-directional)" do
    Block.create!(blocker_account: alice, blocked_account: bob)
    service = call(alice, bob)

    expect(service.call).to be(true)
    expect(Conversation.count).to eq(1)
  end
end
