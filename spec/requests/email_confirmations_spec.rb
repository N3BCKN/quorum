require "rails_helper"

# Email confirmation endpoints. The token IS the authorization for show/confirm;
# GET show must NOT mutate state (prefetch/scanner safe), POST confirm performs it.
RSpec.describe "Email confirmations", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:account) { Account.create!(account_name: "newbie", email: "newbie@example.com", password: "password123") }
  let(:token)   { account.generate_token_for(:email_confirmation) }

  def sign_in(acc, password: "password123")
    post session_path, params: { email: acc.email, password: password }
  end

  before { host! "example.com" }

  describe "GET /confirm-email/:token (landing page)" do
    it "renders the confirm page WITHOUT confirming (no GET mutation)" do
      get email_confirmation_path(token: token)
      expect(response).to have_http_status(:ok)
      expect(account.reload.email_confirmed?).to be(false)
    end

    it "renders the 'already confirmed' page when the account is confirmed" do
      account.confirm_email!
      # A fresh token for the now-confirmed account still resolves to it.
      get email_confirmation_path(token: account.generate_token_for(:email_confirmation))
      expect(response).to have_http_status(:ok)
    end

    it "returns 410 Gone for a garbage token" do
      get email_confirmation_path(token: "not-a-real-token")
      expect(response).to have_http_status(:gone)
    end

    it "returns 410 Gone for an expired token" do
      issued = token
      travel 25.hours do
        get email_confirmation_path(token: issued)
        expect(response).to have_http_status(:gone)
      end
    end
  end

  describe "POST /confirm-email/:token" do
    it "confirms the account and redirects" do
      post email_confirmation_confirm_path(token: token)
      expect(account.reload.email_confirmed?).to be(true)
      expect(response).to redirect_to(root_path)
    end

    it "does NOT grant a session to a logged-out visitor holding the link" do
      post email_confirmation_confirm_path(token: token)
      # The token confirms the email but must not log anyone in. Following the
      # redirect therefore bounces to sign-in, not the authenticated dashboard.
      follow_redirect!
      expect(response).to redirect_to(new_session_path)
    end

    it "returns 410 Gone for an expired token without confirming" do
      issued = token
      travel 25.hours do
        post email_confirmation_confirm_path(token: issued)
        expect(response).to have_http_status(:gone)
      end
      expect(account.reload.email_confirmed?).to be(false)
    end
  end

  describe "POST /confirm-email/resend (rate limited)" do
    before { sign_in(account) }

    it "enqueues a fresh confirmation email for an unconfirmed signed-in user" do
      expect {
        post email_confirmation_resend_path
      }.to have_enqueued_mail(EmailConfirmationMailer, :confirm)
      expect(response).to redirect_to(email_confirmation_pending_path)
    end

    it "throttles repeated resends" do
      3.times { post email_confirmation_resend_path }
      post email_confirmation_resend_path # 4th within the window
      expect(response).to redirect_to(email_confirmation_pending_path)
      expect(flash[:alert]).to match(/too quickly/i)
    end
  end
end
