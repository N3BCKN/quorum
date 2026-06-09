require "rails_helper"

# Server-side enforcement of message edit (PATCH) and soft-delete (DELETE) in both
# rooms and DMs. The UI controls are cosmetic; these specs prove the POST itself is
# gated by MessagePolicy and that an authorized change enqueues the live-update
# broadcast. (Visibility/markup is covered by visual-qa, not here.)
RSpec.describe "Message edit & delete", type: :request do
  include ActiveJob::TestHelper

  let(:owner)        { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:moderator)    { Account.create!(account_name: "mod", email: "mod@example.com", password: "password123") }
  let(:member)       { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:other_member) { Account.create!(account_name: "other", email: "other@example.com", password: "password123") }
  let(:channel)      { Channel.create!(name: "General", owner: owner) }
  let(:room)         { channel.rooms.create!(name: "Open") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: moderator, display_name: "Mod", role: :moderator)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
    channel.memberships.create!(account: other_member, display_name: "Other", role: :member)
  end

  describe "editing a room message (author-only)" do
    let!(:message) { room.messages.create!(author: member, body: "original") }

    it "lets the author edit the body, stamps edited_at, and broadcasts the update" do
      sign_in(member)

      expect {
        patch channel_room_message_path(channel, room, message), params: { message: { body: "edited text" } }
      }.to have_enqueued_job(BroadcastMessageUpdateJob).with(message.id)

      expect(response).to have_http_status(:no_content)
      message.reload
      expect(message.body).to eq("edited text")
      expect(message.edited_at).to be_present
    end

    it "rejects another member editing someone else's message (no change, no broadcast)" do
      sign_in(other_member)

      expect {
        patch channel_room_message_path(channel, room, message), params: { message: { body: "hijacked" } }
      }.not_to have_enqueued_job(BroadcastMessageUpdateJob)

      expect(response).to have_http_status(:redirect)
      expect(message.reload.body).to eq("original")
      expect(message.edited_at).to be_nil
    end
  end

  describe "deleting a room message (author or moderator)" do
    let!(:message) { room.messages.create!(author: member, body: "original") }

    it "rejects a plain member deleting someone else's message" do
      sign_in(other_member)

      delete channel_room_message_path(channel, room, message)

      expect(response).to have_http_status(:redirect)
      expect(message.reload.deleted_at).to be_nil
    end

    it "lets a moderator soft-delete another member's message and broadcasts the tombstone" do
      sign_in(moderator)

      expect {
        delete channel_room_message_path(channel, room, message)
      }.to have_enqueued_job(BroadcastMessageUpdateJob).with(message.id)

      expect(response).to have_http_status(:no_content)
      expect(message.reload.deleted_at).to be_present
    end
  end

  describe "deleting a DM message (author-only — no roles)" do
    let(:conversation) do
      convo = Conversation.create!(kind: :group)
      convo.conversation_participants.create!(account: member)
      convo.conversation_participants.create!(account: other_member)
      convo
    end
    let!(:dm) { conversation.messages.create!(author: member, body: "hello") }

    it "lets the author delete their own DM" do
      sign_in(member)

      expect {
        delete conversation_message_path(conversation, dm)
      }.to have_enqueued_job(BroadcastMessageUpdateJob).with(dm.id)

      expect(response).to have_http_status(:no_content)
      expect(dm.reload.deleted_at).to be_present
    end

    it "rejects the other participant deleting someone else's DM" do
      sign_in(other_member)

      delete conversation_message_path(conversation, dm)

      expect(response).to have_http_status(:redirect)
      expect(dm.reload.deleted_at).to be_nil
    end
  end
end
