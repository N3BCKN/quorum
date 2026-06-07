require "rails_helper"

# Guards the password-change flow: an account that already has a password must
# prove knowledge of the current one before it can be changed.
RSpec.describe "Settings::Passwords", type: :request do
  let(:account) { Account.create!(email: "user@example.com", password: "oldpassword1") }

  def sign_in(email:, password:)
    post session_path, params: { email: email, password: password }
  end

  # Align the request host with the app's root_url host so the post-login
  # redirect isn't treated as a cross-host (open) redirect in the test env.
  before do
    host! "example.com"
    sign_in(email: account.email, password: "oldpassword1")
  end

  it "rejects the change without the current password" do
    patch settings_password_path, params: {
      account: { password: "newpassword1", password_confirmation: "newpassword1" }
    }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(account.reload.authenticate("newpassword1")).to be_falsey
    expect(account.authenticate("oldpassword1")).to be_truthy
  end

  it "rejects the change with a wrong current password" do
    patch settings_password_path, params: {
      account: { current_password: "wrongpassword", password: "newpassword1", password_confirmation: "newpassword1" }
    }

    expect(response).to have_http_status(:unprocessable_entity)
    expect(account.reload.authenticate("newpassword1")).to be_falsey
  end

  it "changes the password when the current one is correct" do
    patch settings_password_path, params: {
      account: { current_password: "oldpassword1", password: "newpassword1", password_confirmation: "newpassword1" }
    }

    expect(response).to redirect_to(settings_password_path)
    expect(account.reload.authenticate("newpassword1")).to be_truthy
  end
end
