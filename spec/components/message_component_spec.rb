require "rails_helper"

RSpec.describe MessageComponent, type: :component do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  # account_name (global handle) is deliberately different from the per-channel
  # display_name so we can prove the render uses the right one.
  let(:author)  { Account.create!(email: "author@example.com", password: "password123", account_name: "globalhandle") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:membership) { channel.memberships.create!(account: author, display_name: "Channel Persona", role: :member) }
  let(:message) { room.messages.create!(author: author, body: "Hello team") }

  it "renders the author's Membership#display_name, not Account#account_name" do
    render_inline(described_class.new(message: message, display_name: membership.display_name))

    expect(rendered_content).to include("Channel Persona")
    expect(rendered_content).to include("Hello team")
    # The global handle is never shown as the visible name — it appears only in the
    # profile-card URL (the card itself opens the global identity by handle).
    expect(rendered_content).to include("/accounts/globalhandle/card")
    expect(rendered_content).not_to include(">globalhandle<")
  end

  it "renders a tombstone for a soft-deleted message and hides its body" do
    message.soft_delete!

    render_inline(described_class.new(message: message, display_name: membership.display_name))

    expect(rendered_content).to include("This message was deleted")
    expect(rendered_content).not_to include("Hello team")
  end
end
