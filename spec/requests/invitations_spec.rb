require "rails_helper"

# Anti-spam on POST /channels/:id/invitations (InvitationsController#create). Email
# invites trigger outbound mail, so issuance is capped per account. Two limits stack:
# a 20/min burst (pre-existing) and a 30/hour volume cap (this slice). These specs
# focus on the hourly cap — the burst counter is cleared between posts so the hourly
# limit is what surfaces. The action's authorization/sending logic is untouched.
RSpec.describe "Invitations rate limiting", type: :request do
  include ActiveJob::TestHelper

  let(:admin)   { Account.create!(account_name: "admin", email: "admin@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: admin) }

  def sign_in(account)
    post session_path, params: { email: account.email, password: "password123" }
  end

  # Neutralize the 20/min BURST limit so the 30/hour cap is the binding constraint
  # under test. Burst key has no `name:`; the hourly key is namespaced "hourly".
  def clear_invite_burst
    Rails.application.config.x.rate_limit_store.delete("rate-limit:invitations:#{admin.id}")
  end

  before do
    host! "example.com"
    admin.confirm_email! # require_confirmed_email gates :create
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
    sign_in(admin)
  end

  describe "hourly volume cap (30/hour per account)" do
    it "blocks issuance once the hourly cap is exceeded" do
      30.times do |i|
        clear_invite_burst
        post channel_invitations_path(channel), params: { invitation: { email: "invitee#{i}@example.com" } }
        expect(response).to redirect_to(channel_invitations_path(channel))
        follow_redirect!
        expect(response.body).not_to include("wait a while before sending more")
      end

      # 31st within the hour is refused by the hourly cap.
      clear_invite_burst
      post channel_invitations_path(channel), params: { invitation: { email: "one-too-many@example.com" } }
      follow_redirect!
      expect(response.body).to include("wait a while before sending more")
    end
  end

  describe "legitimate pace" do
    it "lets a handful of invitations through" do
      expect {
        3.times do |i|
          post channel_invitations_path(channel), params: { invitation: { email: "ok#{i}@example.com" } }
          expect(response).to redirect_to(channel_invitations_path(channel))
        end
      }.to change(Invitation, :count).by(3)
    end
  end
end
