require "rails_helper"

# Deep-linking from search: opening a room with ?message_id=<id> loads the window
# ENDING at that message, so a message far outside the newest-50 window is rendered
# into the page (the timeline then scrolls to + flashes it client-side). Without the
# param the same old message is absent (only the newest window loads).
RSpec.describe "Room message deep link", type: :request do
  let(:owner)   { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
  end

  it "renders a historical message when deep-linked, but not on a plain open" do
    old_message = room.messages.create!(author: owner, body: "the needle")
    # Push it well outside the newest PAGE_SIZE window.
    (RoomMessagePage::PAGE_SIZE + 5).times { |i| room.messages.create!(author: owner, body: "filler #{i}") }

    sign_in(owner)

    get channel_room_path(channel, room)
    expect(response.body).not_to include("message_#{old_message.id}")

    get channel_room_path(channel, room, message_id: old_message.id)
    expect(response.body).to include("message_#{old_message.id}")
  end
end
