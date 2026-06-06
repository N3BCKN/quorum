require "rails_helper"

RSpec.describe Identity, type: :model do
  let(:account) { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }

  describe "validations" do
    it "is valid with provider, uid and an account" do
      identity = account.identities.new(provider: "google_oauth2", uid: "123")
      expect(identity).to be_valid
    end

    it "requires a provider" do
      identity = account.identities.new(uid: "123")
      expect(identity).not_to be_valid
      expect(identity.errors[:provider]).to be_present
    end

    it "requires a uid" do
      identity = account.identities.new(provider: "google_oauth2")
      expect(identity).not_to be_valid
      expect(identity.errors[:uid]).to be_present
    end

    it "enforces uid uniqueness scoped to provider" do
      account.identities.create!(provider: "google_oauth2", uid: "123")
      dup = Account
        .create!(account_name: "bob", email: "bob@example.com", password: "password123")
        .identities.new(provider: "google_oauth2", uid: "123")
      expect(dup).not_to be_valid
      expect(dup.errors[:uid]).to be_present
    end

    it "allows the same uid under a different provider" do
      account.identities.create!(provider: "google_oauth2", uid: "123")
      other = account.identities.new(provider: "linkedin", uid: "123")
      expect(other).to be_valid
    end
  end

  describe "associations" do
    it "belongs to an account" do
      assoc = Identity.reflect_on_association(:account)
      expect(assoc.macro).to eq(:belongs_to)
    end
  end
end
