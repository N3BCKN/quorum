require "rails_helper"

RSpec.describe RecoveryCode, type: :model do
  let(:account) { Account.create!(email: "rc@example.com", password: "password123") }

  describe ".generate_batch_for" do
    it "creates a full batch and returns the raw codes (the only time they exist plaintext)" do
      raws = described_class.generate_batch_for(account)

      expect(raws.size).to eq(described_class::BATCH_SIZE)
      expect(account.recovery_codes.count).to eq(described_class::BATCH_SIZE)
      expect(raws).to all(match(/\A[a-z0-9]{#{described_class::RAW_LENGTH}}\z/))
    end

    it "stores only bcrypt digests, never the raw code" do
      raws = described_class.generate_batch_for(account)

      account.recovery_codes.each do |rc|
        expect(rc.code_digest).to start_with("$2") # bcrypt hash marker
        expect(raws).not_to include(rc.code_digest)
      end
    end

    it "replaces any previous batch" do
      first = described_class.generate_batch_for(account)
      described_class.generate_batch_for(account)

      expect(account.recovery_codes.count).to eq(described_class::BATCH_SIZE)
      stored = account.recovery_codes.reload.detect { |rc| rc.matches?(first.first) }
      expect(stored).to be_nil # old codes gone
    end
  end

  describe "#matches?" do
    it "matches the raw code, ignoring grouping/whitespace/case the user types back" do
      raw = described_class.generate_batch_for(account).first
      rc = account.recovery_codes.detect { |c| c.matches?(raw) }

      expect(rc.matches?(raw)).to be(true)
      expect(rc.matches?("#{raw[0..4]}-#{raw[5..9]}")).to be(true)
      expect(rc.matches?(raw.upcase)).to be(true)
      expect(rc.matches?("not-the-code")).to be(false)
    end
  end
end
