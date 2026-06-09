require "rails_helper"

# Server-side enforcement of Room#post_policy on message creation. The composer
# hide/notice is cosmetic; these specs prove the POST itself is gated by
# MessagePolicy#create? and — crucially — that a rejected post neither persists a
# message NOR enqueues the live-delivery broadcast (no save → no broadcast).
RSpec.describe "Room posting policy", type: :request do
  include ActiveJob::TestHelper

  let(:owner)     { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:moderator) { Account.create!(account_name: "mod", email: "mod@example.com", password: "password123") }
  let(:member)    { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:channel)   { Channel.create!(name: "General", owner: owner) }

  let(:restricted_room) { channel.rooms.create!(name: "Ann", post_policy: :restricted) }
  let(:locked_room)     { channel.rooms.create!(name: "Closed", post_policy: :locked) }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: moderator, display_name: "Mod", role: :moderator)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  describe "posting in a restricted (announcement) room" do
    it "rejects a plain member: no message created, no broadcast enqueued" do
      sign_in(member)

      expect {
        post channel_room_messages_path(channel, restricted_room), params: { message: { body: "hi" } }
      }.not_to change(Message, :count)

      expect(response).to have_http_status(:redirect)
      expect(BroadcastRoomMessageJob).not_to have_been_enqueued
    end

    it "lets a moderator post: message created and broadcast enqueued" do
      sign_in(moderator)

      expect {
        post channel_room_messages_path(channel, restricted_room),
             params: { message: { body: "announcement" } }, as: :turbo_stream
      }.to change(Message, :count).by(1).and have_enqueued_job(BroadcastRoomMessageJob)
    end
  end

  describe "posting in a locked (closed) room" do
    it "rejects even a channel admin: no message, no broadcast" do
      sign_in(owner)

      expect {
        post channel_room_messages_path(channel, locked_room), params: { message: { body: "hi" } }
      }.not_to change(Message, :count)

      expect(response).to have_http_status(:redirect)
      expect(BroadcastRoomMessageJob).not_to have_been_enqueued
    end
  end
end
