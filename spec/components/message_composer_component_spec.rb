require "rails_helper"

# The composer is reused for the main room composer AND thread replies (THREADS-1). The
# main (parent_message: nil) branch MUST stay byte-for-byte unchanged — the messages
# create.turbo_stream resets it by the literal id "#{dom_id(room)}_composer".
RSpec.describe MessageComposerComponent, type: :component do
  let(:owner)   { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  it "main composer keeps the unchanged dom id and posts to the room messages path" do
    render_inline(described_class.new(channel: channel, room: room))

    expect(rendered_content).to include("id=\"#{ActionView::RecordIdentifier.dom_id(room)}_composer\"")
    expect(rendered_content).to include("action=\"#{Rails.application.routes.url_helpers.channel_room_messages_path(channel, room)}\"")
  end

  it "thread composer namespaces the dom id by root and posts to the replies path" do
    root = room.messages.create!(author: owner, body: "root")
    render_inline(described_class.new(channel: channel, room: room, parent_message: root))

    expect(rendered_content).to include("id=\"#{ActionView::RecordIdentifier.dom_id(room)}_thread_#{root.id}_composer\"")
    expect(rendered_content).to include(Rails.application.routes.url_helpers.channel_room_message_replies_path(channel, room, root))
  end
end
