require "rails_helper"

# The serializer IS the public contract: it must expose exactly the whitelisted fields
# and, by construction, never a sensitive one — independent of what the controller does.
RSpec.describe Api::V1::AccountSerializer do
  let(:account) { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }

  subject(:payload) { described_class.new(account).as_json }

  it "exposes exactly the whitelisted keys" do
    expect(payload.keys).to contain_exactly(:id, :account_name, :email, :status, :created_at)
  end

  it "serializes the values as the public contract" do
    expect(payload[:id]).to eq(account.id)
    expect(payload[:account_name]).to eq("owner")
    expect(payload[:email]).to eq("owner@example.com")
    expect(payload[:status]).to eq("offline")           # enum label string, not the integer
    expect(payload[:created_at]).to eq(account.created_at.iso8601)
  end

  it "never exposes sensitive fields" do
    expect(payload.keys).not_to include(:password_digest, :totp_secret, :last_totp_step, :totp_enabled_at)
  end
end
