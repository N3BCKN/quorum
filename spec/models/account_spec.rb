require "rails_helper"

RSpec.describe Account, type: :model do
  describe "validations" do
    it "is valid with email and a password (account_name set later)" do
      account = Account.new(email: "alice@example.com", password: "password123")
      expect(account).to be_valid
    end

    it "is valid without an account_name (chosen later in onboarding)" do
      account = Account.new(email: "noname@example.com", password: "password123")
      expect(account).to be_valid
      expect(account.account_name).to be_nil
    end

    it "requires an email" do
      account = Account.new(account_name: "alice", password: "password123")
      expect(account).not_to be_valid
      expect(account.errors[:email]).to be_present
    end

    it "rejects a malformed email" do
      account = Account.new(account_name: "alice", email: "not-an-email", password: "password123")
      expect(account).not_to be_valid
      expect(account.errors[:email]).to be_present
    end

    it "enforces case-insensitive email uniqueness" do
      Account.create!(account_name: "alice", email: "alice@example.com", password: "password123")
      dup = Account.new(account_name: "alice2", email: "ALICE@example.com", password: "password123")
      expect(dup).not_to be_valid
      expect(dup.errors[:email]).to be_present
    end

    it "enforces case-insensitive account_name uniqueness" do
      Account.create!(account_name: "alice", email: "alice@example.com", password: "password123")
      dup = Account.new(account_name: "ALICE", email: "alice2@example.com", password: "password123")
      expect(dup).not_to be_valid
      expect(dup.errors[:account_name]).to be_present
    end
  end

  describe "OAuth-only accounts" do
    it "is valid without a password (nullable password_digest)" do
      account = Account.new(account_name: "bob", email: "bob@example.com")
      expect(account).to be_valid
    end
  end

  describe "password length" do
    it "rejects a password shorter than 8 characters" do
      account = Account.new(account_name: "carol", email: "carol@example.com", password: "short")
      expect(account).not_to be_valid
      expect(account.errors[:password]).to be_present
    end
  end

  describe "associations" do
    it "has many identities (destroyed with the account)" do
      assoc = Account.reflect_on_association(:identities)
      expect(assoc.macro).to eq(:has_many)
      expect(assoc.options[:dependent]).to eq(:destroy)
    end

    it "has many sessions (destroyed with the account)" do
      assoc = Account.reflect_on_association(:sessions)
      expect(assoc.macro).to eq(:has_many)
      expect(assoc.options[:dependent]).to eq(:destroy)
    end
  end
end
