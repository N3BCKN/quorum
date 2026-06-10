require "rails_helper"

RSpec.describe OmniauthAuthenticator do
  # Minimal OmniAuth-shaped hash. email_verified lives at extra.raw_info for Google.
  def auth_hash(email:, uid: "uid-123", provider: "google_oauth2", verified: true, name: "New Person")
    {
      "provider" => provider,
      "uid" => uid,
      "info" => { "email" => email, "name" => name },
      "extra" => { "raw_info" => { "email_verified" => verified } }
    }
  end

  describe "email confirmation on OAuth sign-up" do
    it "confirms a brand-new account when the provider asserts a verified email" do
      result = described_class.new(auth_hash(email: "verified@example.com", verified: true)).call

      expect(result).to be_ok
      expect(result.account.email_confirmed?).to be(true)
    end

    it "leaves a brand-new account unconfirmed when the email is not verified" do
      result = described_class.new(auth_hash(email: "unverified@example.com", verified: false)).call

      expect(result).to be_ok
      expect(result.account.email_confirmed?).to be(false)
    end

    it "leaves it unconfirmed when no email_verified flag is present" do
      hash = auth_hash(email: "noflag@example.com")
      hash["extra"]["raw_info"].delete("email_verified")

      result = described_class.new(hash).call

      expect(result).to be_ok
      expect(result.account.email_confirmed?).to be(false)
    end
  end

  describe "auto-linking to an existing account" do
    it "confirms a previously-unconfirmed account on a verified, matching email" do
      existing = Account.create!(email: "existing@example.com", password: "password123")
      existing.update_column(:email_confirmed_at, nil) # ensure unconfirmed start

      result = described_class.new(auth_hash(email: "existing@example.com", verified: true)).call

      expect(result).to be_ok
      expect(result.account).to eq(existing)
      expect(existing.reload.email_confirmed?).to be(true)
    end
  end
end
