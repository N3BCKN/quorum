require "rails_helper"

RSpec.describe TwoFactor::Enable do
  let(:account) { Account.create!(email: "enable@example.com", password: "password123") }
  let(:secret)  { Account.generate_totp_secret }
  let(:code)    { ROTP::TOTP.new(secret).now }

  it "confirms the secret and persists it WITHOUT activating, and mints recovery codes" do
    service = described_class.new(account: account, secret: secret, code: code)

    expect(service.call).to be(true)
    expect(account.reload.totp_secret).to eq(secret)
    expect(account.totp_enabled_at).to be_nil           # NOT active yet
    expect(account.two_factor_enabled?).to be(false)
    expect(account.last_totp_step).not_to be_nil        # seeds replay guard
    expect(service.recovery_codes.size).to eq(RecoveryCode::BATCH_SIZE)
    expect(account.recovery_codes.count).to eq(RecoveryCode::BATCH_SIZE)
  end

  it "rejects a wrong code and changes nothing" do
    service = described_class.new(account: account, secret: secret, code: "000000")

    expect(service.call).to be(false)
    expect(service.error).to be_present
    expect(account.reload.totp_secret).to be_nil
    expect(account.recovery_codes).to be_empty
  end

  it "writes the secret as ciphertext at rest" do
    described_class.new(account: account, secret: secret, code: code).call

    raw = Account.connection.select_value("SELECT totp_secret FROM accounts WHERE id = #{account.id}")
    expect(raw).not_to eq(secret)
  end
end
