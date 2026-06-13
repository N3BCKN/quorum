require "rails_helper"

# Threads (THREADS-1): the reply panel (#show) and posting a reply (#create). A reply is
# an ordinary Message with parent_message_id set, created through the SHARED
# CreateRoomMessage pipeline — so it inherits MessagePolicy#create? (RoomPolicy#post?) and
# never leaks into the main timeline (no main-stream broadcast).
RSpec.describe "Room threads", type: :request do
  include ActiveJob::TestHelper

  let(:owner)  { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member) { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:locked_room) { channel.rooms.create!(name: "Closed", post_policy: :locked) }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  describe "GET #show" do
    it "renders the thread panel with the root and its replies for a member" do
      sign_in(member)
      root  = room.messages.create!(author: owner, body: "root message")
      reply = room.messages.create!(author: member, body: "a reply", parent_message: root)

      get channel_room_message_thread_path(channel, room, root)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("root message")
      expect(response.body).to include("a reply")
      expect(response.body).to include("thread_message_#{root.id}_replies_list")
    end

    it "denies a non-member" do
      stranger = Account.create!(account_name: "stranger", email: "s@example.com", password: "password123")
      sign_in(stranger)
      root = room.messages.create!(author: owner, body: "root")

      get channel_room_message_thread_path(channel, room, root)

      expect(response).not_to have_http_status(:ok)
    end
  end

  describe "POST #create" do
    it "posts a reply (parent set) that does NOT broadcast to the main timeline" do
      sign_in(member)
      root = room.messages.create!(author: owner, body: "root")

      expect {
        post channel_room_message_replies_path(channel, room, root),
             params: { message: { body: "my reply" } }, as: :turbo_stream
      }.to change(Message, :count).by(1)

      reply = Message.last
      expect(reply.parent_message_id).to eq(root.id)
      expect(reply.body).to eq("my reply")
      expect(BroadcastRoomMessageJob).not_to have_been_enqueued
    end

    it "bumps the root's replies_count" do
      sign_in(member)
      root = room.messages.create!(author: owner, body: "root")

      post channel_room_message_replies_path(channel, room, root),
           params: { message: { body: "reply" } }, as: :turbo_stream

      expect(root.reload.replies_count).to eq(1)
    end

    it "rejects a reply to a soft-deleted root (422, nothing created)" do
      sign_in(member)
      root = room.messages.create!(author: owner, body: "root")
      root.soft_delete!

      expect {
        post channel_room_message_replies_path(channel, room, root),
             params: { message: { body: "too late" } }, as: :turbo_stream
      }.not_to change(Message, :count)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "rejects a reply in a locked room (post? policy), nothing created" do
      sign_in(member)
      root = locked_room.messages.create!(author: owner, body: "root")

      expect {
        post channel_room_message_replies_path(channel, locked_room, root),
             params: { message: { body: "nope" } }, as: :turbo_stream
      }.not_to change(Message, :count)

      expect(response).to have_http_status(:redirect)
    end
  end
end
