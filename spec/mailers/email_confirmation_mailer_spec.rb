require "rails_helper"

RSpec.describe EmailConfirmationMailer, type: :mailer do
  let(:account) { Account.create!(email: "confirm@example.com", password: "password123") }

  describe "#confirm" do
    subject(:mail) { described_class.with(account: account).confirm }

    it "is addressed to the account with a confirmation subject" do
      expect(mail.to).to eq([ account.email ])
      expect(mail.subject).to eq("Confirm your email for Quorum")
    end

    it "embeds a confirmation link whose token resolves back to the account" do
      body = mail.body.encoded
      expect(body).to match(%r{/confirm-email/})

      token = body[%r{/confirm-email/([^\s"<]+)}, 1]
      expect(Account.find_by_token_for(:email_confirmation, token)).to eq(account)
    end
  end
end
