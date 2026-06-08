require "rails_helper"

# The profile's "Send message" button posts to the existing DM entry point
# (ConversationsController#create with other_account_id). This guards the loop the
# profile slice closes: starting a DM must reuse the existing 1:1 conversation
# (dedup), never create a duplicate.
RSpec.describe "Conversations (DM entry point)", type: :request do
  let(:viewer) { Account.create!(account_name: "viewer", email: "viewer@example.com", password: "password123") }
  let(:other)  { Account.create!(account_name: "otherperson", email: "other@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    # Share a channel so AccountPolicy#direct_message? permits the DM.
    channel = Channel.create!(name: "Shared", owner: viewer)
    channel.memberships.create!(account: viewer, display_name: "ViewerName", role: :admin)
    channel.memberships.create!(account: other, display_name: "OtherName", role: :member)
    sign_in(viewer)
  end

  it "reuses the existing 1:1 conversation instead of creating a duplicate" do
    expect {
      post conversations_path, params: { other_account_id: other.id }
    }.to change(Conversation, :count).by(1)

    first = Conversation.order(:id).last

    expect {
      post conversations_path, params: { other_account_id: other.id }
    }.not_to change(Conversation, :count)

    expect(response).to redirect_to(first)
  end

  it "links the conversation header identity to the other person's profile" do
    post conversations_path, params: { other_account_id: other.id }
    conversation = Conversation.order(:id).last

    get conversation_path(conversation)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(account_path(other))
  end

  it "refuses to start a DM with someone you share no channel with" do
    stranger = Account.create!(account_name: "stranger", email: "stranger@example.com", password: "password123")

    expect {
      post conversations_path, params: { other_account_id: stranger.id }
    }.not_to change(Conversation, :count)

    expect(response).to redirect_to(conversations_path)
  end
end
