require "rails_helper"

RSpec.describe ApiToken, type: :model do
  let(:account) { Account.create!(email: "tok@example.com", password: "password123") }

  describe ".issue" do
    it "returns [token, raw] with the raw token shown exactly once" do
      token, raw = described_class.issue(account: account, name: "CI bot", scopes: [ "read" ])

      expect(raw).to start_with(ApiToken::PREFIX)
      expect(token).to be_a(described_class)
      expect(token).not_to be_persisted
    end

    it "persists only the digest + prefix — never the raw token" do
      token, raw = described_class.issue(account: account, name: "CI bot", scopes: %w[read write])
      token.save!
      token.reload

      expect(token.token_digest).to eq(described_class.digest_for(raw))
      expect(token.token_digest).to match(/\A[0-9a-f]{64}\z/) # SHA-256 hex
      # The raw token appears in NO stored column.
      expect(token.attributes.values).not_to include(raw)
    end

    it "stores the visible head of the raw token as the prefix" do
      token, raw = described_class.issue(account: account, name: "CI bot", scopes: [ "read" ])

      expect(token.token_prefix).to eq(raw[0, ApiToken::PREFIX_LENGTH])
      expect(token.token_prefix).to start_with(ApiToken::PREFIX)
    end

    it "drops any scope outside read/write before building" do
      token, = described_class.issue(account: account, name: "CI bot", scopes: %w[read admin delete])

      expect(token.scopes).to eq(%w[read])
    end

    it "produces a unique digest per issued token" do
      a, = described_class.issue(account: account, name: "a", scopes: [ "read" ])
      b, = described_class.issue(account: account, name: "b", scopes: [ "read" ])

      expect(a.token_digest).not_to eq(b.token_digest)
    end
  end

  describe "validations" do
    def build_token(attrs = {})
      account.api_tokens.new({ name: "t", token_digest: "d", token_prefix: "qrm_abc", scopes: [ "read" ] }.merge(attrs))
    end

    it "requires a name" do
      expect(build_token(name: nil)).not_to be_valid
    end

    it "caps the name length at 255 characters" do
      expect(build_token(name: "a" * 255)).to be_valid
      expect(build_token(name: "a" * 256)).not_to be_valid
    end

    it "requires at least one scope" do
      expect(build_token(scopes: [])).not_to be_valid
    end

    it "rejects scopes outside read/write" do
      expect(build_token(scopes: %w[read admin])).not_to be_valid
    end

    it "accepts read and write" do
      expect(build_token(scopes: %w[read write])).to be_valid
    end

    it "enforces digest uniqueness" do
      build_token(token_digest: "dup").save!
      expect(build_token(token_digest: "dup")).not_to be_valid
    end
  end

  describe "status & revocation" do
    it "is active when neither revoked nor expired" do
      token, = described_class.issue(account: account, name: "t", scopes: [ "read" ], expires_at: 1.day.from_now)
      token.save!

      expect(token.active?).to be(true)
      expect(token.status).to eq(:active)
    end

    it "#revoke! soft-revokes by setting revoked_at" do
      token, = described_class.issue(account: account, name: "t", scopes: [ "read" ])
      token.save!

      expect { token.revoke! }.to change(token, :revoked?).from(false).to(true)
      expect(token.revoked_at).to be_present
      expect(token.status).to eq(:revoked)
      expect(token.active?).to be(false)
    end

    it "reports an expired token as expired (and not active)" do
      token, = described_class.issue(account: account, name: "t", scopes: [ "read" ], expires_at: 1.day.ago)
      token.save!

      expect(token.expired?).to be(true)
      expect(token.status).to eq(:expired)
      expect(token.active?).to be(false)
    end

    it "treats a nil expiry as never-expiring" do
      token, = described_class.issue(account: account, name: "t", scopes: [ "read" ], expires_at: nil)
      token.save!

      expect(token.expired?).to be(false)
    end

    it ".active excludes revoked and expired tokens" do
      live,    = described_class.issue(account: account, name: "live", scopes: [ "read" ])
      revoked, = described_class.issue(account: account, name: "revoked", scopes: [ "read" ])
      expired, = described_class.issue(account: account, name: "expired", scopes: [ "read" ], expires_at: 1.day.ago)
      live.save!
      revoked.save!
      revoked.revoke!
      expired.save!

      expect(account.api_tokens.active).to contain_exactly(live)
    end
  end
end
