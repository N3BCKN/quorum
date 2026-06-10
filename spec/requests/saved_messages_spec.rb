require "rails_helper"

# End-to-end guard for the global "Saved messages" view: it renders, shows ONLY the
# viewer's own saves, never leaks content from a space the viewer can't read, and
# reflects an unsave (the data-level guarantee behind the inline Unsave button).
RSpec.describe "Saved messages", type: :request do
  let(:me)    { Account.create!(account_name: "me", email: "me@example.com", password: "password123") }
  let(:other) { Account.create!(account_name: "other", email: "other@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before { host! "example.com" }

  it "renders the saved page for a signed-in account" do
    sign_in(me)
    get saved_path
    expect(response).to have_http_status(:ok)
  end

  it "shows the viewer's own saved message and a jump link to the original" do
    channel = Channel.create!(name: "Mine", owner: me)
    channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
    message = channel.rooms.create!(name: "open").messages.create!(author: me, body: "remember this")
    me.saved_messages.create!(message: message)

    sign_in(me)
    get saved_path

    expect(response.body).to include("remember this")
    expect(response.body).to include("message_id=#{message.id}") # jump-to-original deep link
  end

  it "never shows a save whose message is in a channel the viewer can't read" do
    theirs = Channel.create!(name: "Theirs", owner: other)
    theirs.memberships.create!(account: other, display_name: "Other", role: :member)
    hidden = theirs.rooms.create!(name: "open").messages.create!(author: other, body: "secret content")
    # Even if a save row somehow exists, the read boundary must hide it.
    me.saved_messages.create!(message: hidden)

    sign_in(me)
    get saved_path

    expect(response.body).not_to include("secret content")
    expect(response.body).not_to include("message_id=#{hidden.id}")
  end

  it "drops the message from the list after the save is removed (unsave)" do
    channel = Channel.create!(name: "Mine", owner: me)
    channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
    message = channel.rooms.create!(name: "open").messages.create!(author: me, body: "remember this")
    me.saved_messages.create!(message: message)

    sign_in(me)
    delete message_save_path(message)
    get saved_path

    expect(response.body).not_to include("remember this")
  end
end
