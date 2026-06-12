require "rails_helper"

# Account 2FA concern: TOTP verification (drift + replay) and the pending-challenge
# signed token.
RSpec.describe TwoFactorAuthenticatable, type: :model do
  let(:account) { Account.create!(email: "tfa@example.com", password: "password123") }
  let(:secret)  { Account.generate_totp_secret }
  let(:totp)    { ROTP::TOTP.new(secret) }

  describe ".verify_totp" do
    it "accepts the current code and returns its step" do
      step = Account.verify_totp(secret: secret, code: totp.now)
      expect(step).to be_a(Integer)
    end

    it "rejects a wrong code" do
      expect(Account.verify_totp(secret: secret, code: "000000")).to be_nil
    end

    it "accepts a code one step behind but rejects two steps behind (±1 drift)" do
      one_behind = totp.at(Time.now - 30)
      two_behind = totp.at(Time.now - 60)

      expect(Account.verify_totp(secret: secret, code: one_behind)).not_to be_nil
      expect(Account.verify_totp(secret: secret, code: two_behind)).to be_nil
    end

    it "rejects replay: a code at or before the last accepted step does not pass again" do
      code = totp.now
      step = Account.verify_totp(secret: secret, code: code)

      expect(Account.verify_totp(secret: secret, code: code, after_step: step)).to be_nil
    end
  end

  describe "secret encryption at rest" do
    it "stores the secret as ciphertext in the column but decrypts in-process" do
      account.update!(totp_secret: secret)

      raw = Account.connection.select_value("SELECT totp_secret FROM accounts WHERE id = #{account.id}")
      expect(raw).not_to eq(secret)
      expect(account.reload.totp_secret).to eq(secret)
    end
  end

  describe ":totp_challenge token" do
    it "round-trips to the account" do
      token = account.generate_token_for(:totp_challenge)
      expect(Account.find_by_token_for(:totp_challenge, token)).to eq(account)
    end

    it "is invalidated once last_totp_step changes (a consumed code kills the token)" do
      token = account.generate_token_for(:totp_challenge)
      account.update!(last_totp_step: 123456)

      expect(Account.find_by_token_for(:totp_challenge, token)).to be_nil
    end
  end

  describe "#two_factor_enabled?" do
    it "is false until totp_enabled_at is set, even with a secret present" do
      account.update!(totp_secret: secret)
      expect(account.two_factor_enabled?).to be(false)

      account.update!(totp_enabled_at: Time.current)
      expect(account.two_factor_enabled?).to be(true)
    end
  end
end
