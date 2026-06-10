require "rails_helper"

# Thin end-to-end guard: the page renders, and the access boundary that the
# service unit-tests cover is honoured through the real request (a hit from an
# accessible room shows; nothing from outside the account's reach leaks).
RSpec.describe "Search", type: :request do
  let(:me)    { Account.create!(account_name: "me", email: "me@example.com", password: "password123") }
  let(:other) { Account.create!(account_name: "other", email: "other@example.com", password: "password123") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before { host! "example.com" }

  it "renders the search page for a signed-in account" do
    sign_in(me)
    get search_path
    expect(response).to have_http_status(:ok)
  end

  it "shows a matching message from an accessible room and not one from a channel the account isn't in" do
    mine = Channel.create!(name: "Mine", owner: me)
    mine.memberships.create!(account: me, display_name: "Me Here", role: :member)
    visible = mine.rooms.create!(name: "open").messages.create!(author: me, body: "needle alpha")

    theirs = Channel.create!(name: "Theirs", owner: other)
    theirs.memberships.create!(account: other, display_name: "Other", role: :member)
    hidden = theirs.rooms.create!(name: "open").messages.create!(author: other, body: "needle beta")

    sign_in(me)
    get search_path, params: { q: "needle" }

    # Result rows deep-link to the message via ?message_id=<id> (jump-to-message).
    expect(response.body).to include("message_id=#{visible.id}")
    expect(response.body).not_to include("message_id=#{hidden.id}")
  end

  it "narrows to the scoped room and excludes hits from another accessible room" do
    mine = Channel.create!(name: "Mine", owner: me)
    mine.memberships.create!(account: me, display_name: "Me Here", role: :member)
    here  = mine.rooms.create!(name: "here")
    there = mine.rooms.create!(name: "there")
    in_scope     = here.messages.create!(author: me, body: "needle alpha")
    out_of_scope = there.messages.create!(author: me, body: "needle beta")

    sign_in(me)
    get search_path, params: { q: "needle", scope: "room", room_id: here.id }

    expect(response.body).to include("message_id=#{in_scope.id}")
    expect(response.body).not_to include("message_id=#{out_of_scope.id}")
  end

  it "does not leak content when scoped to a room the account can't access" do
    theirs = Channel.create!(name: "Theirs", owner: other)
    theirs.memberships.create!(account: other, display_name: "Other", role: :member)
    room = theirs.rooms.create!(name: "secret")
    hidden = room.messages.create!(author: other, body: "needle gamma")

    sign_in(me)
    get search_path, params: { q: "needle", scope: "room", room_id: room.id }

    expect(response.body).not_to include("message_id=#{hidden.id}")
    expect(response.body).not_to include("secret")
  end

  it "rate-limits past the per-minute cap" do
    sign_in(me)
    61.times { get search_path, params: { q: "x" } }
    expect(response).to have_http_status(:too_many_requests)
  end
end
