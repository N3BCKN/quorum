require "rails_helper"

RSpec.describe "Registrations", type: :request do
  before { host! "example.com" }

  describe "POST /registration (email sign-up)" do
    let(:params) do
      { account: { email: "fresh@example.com", password: "password123", password_confirmation: "password123" } }
    end

    it "creates an UNCONFIRMED account and sends a confirmation email" do
      expect {
        post registration_path, params: params
      }.to change(Account, :count).by(1)
        .and have_enqueued_mail(EmailConfirmationMailer, :confirm)

      account = Account.find_by(email: "fresh@example.com")
      expect(account.email_confirmed?).to be(false)
    end

    it "signs the new account in (SOFT policy) and redirects" do
      post registration_path, params: params
      expect(response).to redirect_to(root_url)
    end
  end
end
