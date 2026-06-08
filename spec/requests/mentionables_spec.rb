require "rails_helper"

# The @-autocomplete endpoints. They must only ever surface accounts inside the
# caller's access boundary (room members / conversation participants) and must
# refuse callers without access — the tooltip can't be used to probe for accounts.
RSpec.describe "Mentionables", type: :request do
  let(:viewer)  { Account.create!(account_name: "viewer", email: "viewer@example.com", password: "password123") }
  let(:bob)     { Account.create!(account_name: "bob", email: "bob@example.com", password: "password123") }
  let(:carol)   { Account.create!(account_name: "carol", email: "carol@example.com", password: "password123") }
  let(:outsider) { Account.create!(account_name: "outsider", email: "out@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before { host! "example.com" }

  describe "GET channel/room mentionables" do
    let(:channel) { Channel.create!(name: "General", owner: viewer) }
    let(:room)    { channel.rooms.create!(name: "Open") }

    before do
      channel.memberships.create!(account: viewer, display_name: "ViewerName", role: :admin)
      channel.memberships.create!(account: bob, display_name: "Bobby", role: :member)
    end

    it "suggests fellow members but never the caller" do
      sign_in(viewer)

      get channel_room_mentionables_path(channel, room)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("bob")        # the global handle to insert
      expect(response.body).not_to include("viewer") # no self-mention
    end

    it "matches the query against the per-channel display_name but targets account_name" do
      sign_in(viewer)

      get channel_room_mentionables_path(channel, room), params: { q: "Bobby" }

      expect(response.body).to include("bob")  # found by display_name, mention is the handle
    end

    it "never surfaces a non-member" do
      sign_in(viewer)

      get channel_room_mentionables_path(channel, room), params: { q: "carol" }

      expect(response.body).not_to include("carol")
    end

    it "refuses a caller who is not a member of the room" do
      sign_in(outsider)

      get channel_room_mentionables_path(channel, room)

      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET conversation mentionables" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: viewer, other: bob).tap(&:call).conversation
    end

    it "suggests the other participant, not the caller" do
      sign_in(viewer)

      get conversation_mentionables_path(conversation)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("bob")
      expect(response.body).not_to include("viewer")
    end

    it "refuses a caller who is not a participant" do
      sign_in(outsider)

      get conversation_mentionables_path(conversation)

      expect(response).to redirect_to(root_path)
    end
  end
end
