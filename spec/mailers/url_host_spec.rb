require "rails_helper"

# Verifies that mailer-generated *_url links pick up
# config.action_mailer.default_url_options. Only the test env host is asserted at
# runtime (example.com); the dev (localhost:3000) and production (ENV["APP_HOST"],
# https) hosts are set in their respective config/environments/*.rb files.
RSpec.describe "mailer URL host", type: :mailer do
  it "renders absolute links using the configured host in the test env" do
    account = Account.create!(email: "host@example.com", password: "password123")
    body = EmailConfirmationMailer.with(account: account).confirm.body.encoded

    expect(body).to include("http://example.com/")
    expect(ActionMailer::Base.default_url_options[:host]).to eq("example.com")
  end
end
