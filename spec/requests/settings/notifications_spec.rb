require "rails_helper"

# The email-notification screen only persists toggles that have a real delivery
# backend (direct_messages, mentions, thread_replies). Toggles for features that don't
# exist yet (email_digest, channel_activity) must NOT be saved as working preferences,
# even if a client submits them — we never store a flag we can't honour.
RSpec.describe "Settings::Notifications", type: :request do
  let(:account) { Account.create!(email: "user@example.com", password: "password123") }

  def sign_in(email:, password:)
    post session_path, params: { email: email, password: password }
  end

  before do
    host! "example.com"
    sign_in(email: account.email, password: "password123")
  end

  it "persists the supported toggles and ignores ones without a backend" do
    patch settings_notifications_path, params: {
      account: { notification_preferences: {
        direct_messages: "1",
        mentions: "0",
        thread_replies: "1",
        email_digest: "1",     # no backend — must not be stored
        channel_activity: "1"  # no backend — must not be stored
      } }
    }

    prefs = account.reload.notification_preferences
    expect(prefs).to eq("direct_messages" => true, "mentions" => false, "thread_replies" => true)
    expect(prefs).not_to have_key("email_digest")
    expect(prefs).not_to have_key("channel_activity")
  end
end
