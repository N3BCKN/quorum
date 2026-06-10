require "rails_helper"

RSpec.describe Block do
  let(:blocker) { Account.create!(email: "blocker@example.com", password: "password123") }
  let(:blocked) { Account.create!(email: "blocked@example.com", password: "password123") }

  it "is valid for a distinct ordered pair" do
    expect(described_class.new(blocker_account: blocker, blocked_account: blocked)).to be_valid
  end

  it "belongs to a blocker and a blocked account" do
    block = described_class.create!(blocker_account: blocker, blocked_account: blocked)
    expect(block.blocker_account).to eq(blocker)
    expect(block.blocked_account).to eq(blocked)
  end

  it "rejects a duplicate (blocker, blocked) pair" do
    described_class.create!(blocker_account: blocker, blocked_account: blocked)
    dup = described_class.new(blocker_account: blocker, blocked_account: blocked)
    expect(dup).not_to be_valid
  end

  it "allows the reverse pair (blocking is one-directional)" do
    described_class.create!(blocker_account: blocker, blocked_account: blocked)
    reverse = described_class.new(blocker_account: blocked, blocked_account: blocker)
    expect(reverse).to be_valid
  end

  it "rejects blocking yourself" do
    block = described_class.new(blocker_account: blocker, blocked_account: blocker)
    expect(block).not_to be_valid
    expect(block.errors[:blocked_account_id]).to be_present
  end
end
