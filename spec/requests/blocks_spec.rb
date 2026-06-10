require "rails_helper"

# Blocking is enforced SERVER-SIDE at the DM entry points and is self-only. These
# guard the security-critical behavior: a blocked user can't open or write a DM to
# the blocker, and the block list / actions only ever touch the caller's own list.
RSpec.describe "Blocks", type: :request do
  let(:blocker) { Account.create!(account_name: "amelia", email: "amelia@example.com", password: "password123") }
  let(:blocked) { Account.create!(account_name: "kate", email: "kate@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel = Channel.create!(name: "Shared", owner: blocker)
    channel.memberships.create!(account: blocker, display_name: "Amelia", role: :admin)
    channel.memberships.create!(account: blocked, display_name: "Kate", role: :member)
  end

  describe "creating / removing a block" do
    before { sign_in(blocker) }

    it "blocks another account (self-list) over Turbo" do
      expect {
        post blocks_path, params: { blocked_account_id: blocked.id },
                          headers: { "Accept" => "text/vnd.turbo-stream.html" }
      }.to change { blocker.blocks_made.count }.by(1)

      expect(response).to have_http_status(:ok)
      expect(blocker.blocking?(blocked)).to be(true)
    end

    it "is idempotent on a double block" do
      post blocks_path, params: { blocked_account_id: blocked.id }
      expect {
        post blocks_path, params: { blocked_account_id: blocked.id }
      }.not_to change { blocker.blocks_made.count }
    end

    it "unblocks and re-renders the settings list empty state" do
      blocker.blocks_made.create!(blocked_account: blocked)

      delete block_path(blocked), headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("blocked_users_list")
      expect(blocker.reload.blocking?(blocked)).to be(false)
    end
  end

  describe "DM enforcement (blocked → blocker)" do
    before { blocker.blocks_made.create!(blocked_account: blocked) }

    it "rejects the blocked user STARTING a DM with the blocker (no conversation created)" do
      sign_in(blocked)

      expect {
        post conversations_path, params: { other_account_id: blocker.id }
      }.not_to change(Conversation, :count)

      expect(response).to redirect_to(conversations_path)
    end

    it "rejects the blocked user POSTING into an existing 1:1 with the blocker" do
      # The conversation already exists (e.g. created before the block).
      conversation = FindOrCreateDirectConversation.new(account: blocker, other: blocked).tap(&:call).conversation
      sign_in(blocked)

      expect {
        post conversation_messages_path(conversation),
             params: { message: { body: "hello" } },
             headers: { "Accept" => "text/vnd.turbo-stream.html" }
      }.not_to change(Message, :count)

      # ActionPolicy::Unauthorized → generic redirect (no "you are blocked" leak).
      expect(response).to have_http_status(:found)
    end

    it "still lets the BLOCKER post into the same 1:1 (block is one-directional)" do
      conversation = FindOrCreateDirectConversation.new(account: blocker, other: blocked).tap(&:call).conversation
      sign_in(blocker)

      expect {
        post conversation_messages_path(conversation),
             params: { message: { body: "hi" } },
             headers: { "Accept" => "text/vnd.turbo-stream.html" }
      }.to change(Message, :count).by(1)
    end
  end

  describe "self-only list" do
    it "shows only the caller's own blocked users" do
      blocker.blocks_made.create!(blocked_account: blocked)
      sign_in(blocked) # a different account

      get settings_blocked_users_path

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("amelia")
      expect(response.body).to include("You haven't blocked anyone.")
    end
  end
end
