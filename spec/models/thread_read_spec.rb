require "rails_helper"

RSpec.describe ThreadRead, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123", account_name: "owner") }
  let(:account) { Account.create!(email: "member@example.com", password: "password123", account_name: "member") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:root)    { room.messages.create!(author: owner, body: "thread root") }

  before { channel.memberships.create!(account: owner, display_name: "Owner", role: :admin) }

  it "is valid with an account, root message and last_read_at" do
    expect(ThreadRead.new(account: account, root_message: root, last_read_at: Time.current)).to be_valid
  end

  it "requires the marker fields" do
    read = ThreadRead.new
    expect(read).not_to be_valid
    expect(read.errors[:account]).to be_present
    expect(read.errors[:root_message]).to be_present
    expect(read.errors[:last_read_at]).to be_present
  end

  it "enforces one marker per (account, thread root)" do
    ThreadRead.create!(account: account, root_message: root, last_read_at: Time.current)
    dup = ThreadRead.new(account: account, root_message: root, last_read_at: Time.current)
    expect(dup).not_to be_valid
    expect(dup.errors[:root_message_id]).to be_present
  end
end
