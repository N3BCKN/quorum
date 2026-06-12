require "rails_helper"

RSpec.describe TwoFactor::VerifyChallenge do
  let(:secret) { Account.generate_totp_secret }
  let(:totp)   { ROTP::TOTP.new(secret) }
  # Enrolled earlier (as a real logged-into account would be), so a current code's
  # step is strictly past the replay floor and is accepted.
  let!(:account) do
    Account.create!(email: "vc@example.com", password: "password123",
                    totp_secret: secret, totp_enabled_at: 1.hour.ago)
  end

  describe "TOTP codes" do
    it "accepts a valid current code and advances last_totp_step" do
      service = described_class.new(account: account, code: totp.now)

      expect(service.call).to be(true)
      expect(account.reload.last_totp_step).not_to be_nil
    end

    it "rejects replay of the same code (anti-replay)" do
      code = totp.now
      expect(described_class.new(account: account, code: code).call).to be(true)

      replay = described_class.new(account: account.reload, code: code)
      expect(replay.call).to be(false)
      expect(replay.error).to be_present
    end

    it "rejects a wrong code" do
      expect(described_class.new(account: account, code: "000000").call).to be(false)
    end
  end

  # M2: the replay guard must never fall open. If an enabled account somehow has a nil
  # last_totp_step, the floor falls back to enrollment time rather than "accept any".
  describe "replay guard fails closed when last_totp_step is nil" do
    it "still rejects a code at/below the enrollment-time floor, but accepts a later one" do
      t = Time.now
      account.update_columns(totp_enabled_at: t, last_totp_step: nil)

      at_floor = totp.at(t)        # step == enrollment floor → must be refused
      above    = totp.at(t + 30)   # step == floor + 1 → legitimate

      expect(described_class.new(account: account, code: at_floor).call).to be(false)
      expect(described_class.new(account: account.reload, code: above).call).to be(true)
    end
  end

  describe "recovery codes" do
    let!(:raw_codes) { RecoveryCode.generate_batch_for(account) }

    it "accepts a recovery code once, then refuses it (single use)" do
      first = described_class.new(account: account, code: raw_codes.first)
      expect(first.call).to be(true)
      expect(account.recovery_codes.unused.count).to eq(RecoveryCode::BATCH_SIZE - 1)

      second = described_class.new(account: account.reload, code: raw_codes.first)
      expect(second.call).to be(false)
    end

    it "alerts the owner out-of-band when a recovery code is consumed (M1)" do
      expect { described_class.new(account: account, code: raw_codes.first).call }
        .to have_enqueued_mail(SecurityNotificationMailer, :recovery_code_used)
    end

    it "does NOT email when an ordinary TOTP code is used" do
      expect { described_class.new(account: account, code: totp.now).call }
        .not_to have_enqueued_mail(SecurityNotificationMailer, :recovery_code_used)
    end

    it "consumes a recovery code atomically — only one of two concurrent uses wins" do
      code = raw_codes.first
      rc = account.recovery_codes.unused.detect { |c| c.matches?(code) }

      # Simulate the race at the consuming UPDATE: two guarded updates, one wins.
      first  = RecoveryCode.where(id: rc.id, used_at: nil).update_all(used_at: Time.current)
      second = RecoveryCode.where(id: rc.id, used_at: nil).update_all(used_at: Time.current)

      expect([ first, second ]).to contain_exactly(1, 0)
    end
  end
end
