require "rails_helper"

# Anti-spam-flood throttle on POST .../rooms/:id/messages (MessagesController#create).
# The action's posting/policy logic is unchanged; these specs prove the per-account
# rate_limit caps a flood and that a normal posting pace passes untouched.
RSpec.describe "Messages rate limiting", type: :request do
  include ActiveJob::TestHelper

  let(:owner)   { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member)  { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "general") } # default post_policy: :everyone

  def sign_in(account)
    post session_path, params: { email: account.email, password: "password123" }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
    sign_in(member)
  end

  describe "flood throttle (per account, 30/min)" do
    it "caps a burst: 30 posts succeed, the 31st is refused with 429 and not persisted" do
      30.times do |i|
        post channel_room_messages_path(channel, room),
             params: { message: { body: "msg #{i}" } }, as: :turbo_stream
        expect(response).to have_http_status(:ok)
      end

      expect {
        post channel_room_messages_path(channel, room),
             params: { message: { body: "one too many" } }, as: :turbo_stream
      }.not_to change(Message, :count)

      expect(response).to have_http_status(:too_many_requests)
    end
  end

  describe "normal posting pace" do
    it "lets a handful of messages through under the limit" do
      expect {
        5.times do |i|
          post channel_room_messages_path(channel, room),
               params: { message: { body: "hello #{i}" } }, as: :turbo_stream
          expect(response).to have_http_status(:ok)
        end
      }.to change(Message, :count).by(5)
    end
  end
end
