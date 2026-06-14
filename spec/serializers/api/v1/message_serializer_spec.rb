require "rails_helper"

RSpec.describe Api::V1::MessageSerializer do
  let(:owner)   { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(account_name: "alice", email: "alice@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  def build_message(body: "hey **team**, see @alice", edited_at: nil)
    message = room.messages.new(author: author, body: body, edited_at: edited_at)
    message.save!(validate: false)
    message
  end

  it "exposes exactly the whitelisted keys" do
    payload = described_class.new(build_message, display_name: "Alice (Dev)").as_json
    expect(payload.keys).to contain_exactly(
      :id, :body, :author, :created_at, :edited_at, :parent_message_id, :reply_count
    )
    expect(payload[:author].keys).to contain_exactly(:id, :account_name, :display_name)
  end

  it "exposes a root's parent_message_id as nil and its real reply_count (THREADS-API)" do
    root = build_message
    root.update_columns(replies_count: 3)

    payload = described_class.new(root).as_json

    expect(payload[:parent_message_id]).to be_nil
    expect(payload[:reply_count]).to eq(3)
  end

  it "exposes a reply's parent_message_id and a reply_count of 0 (THREADS-API)" do
    root  = build_message
    reply = room.messages.new(author: author, body: "a reply", parent_message: root)
    reply.save!(validate: false)

    payload = described_class.new(reply).as_json

    expect(payload[:parent_message_id]).to eq(root.id)
    expect(payload[:reply_count]).to eq(0)
  end

  it "returns the body as RAW markdown (no server-side rendering)" do
    payload = described_class.new(build_message(body: "**bold**"), display_name: "x").as_json
    expect(payload[:body]).to eq("**bold**")
    expect(payload[:body]).not_to include("<strong>")
  end

  it "injects the per-channel display_name without querying" do
    message = build_message
    # No memberships exist for the author; an injected name proves the serializer never
    # looks one up itself.
    payload = described_class.new(message, display_name: "Alice (Dev)").as_json
    expect(payload[:author][:display_name]).to eq("Alice (Dev)")
    expect(payload[:author][:account_name]).to eq("alice")
    expect(payload[:author][:id]).to eq(author.id)
  end

  it "renders display_name as nil when none is provided (departed author / DM)" do
    payload = described_class.new(build_message).as_json
    expect(payload[:author][:display_name]).to be_nil
  end

  it "renders edited_at as iso8601 when set and nil otherwise" do
    expect(described_class.new(build_message).as_json[:edited_at]).to be_nil

    edited = build_message(edited_at: Time.current)
    expect(described_class.new(edited).as_json[:edited_at]).to eq(edited.edited_at.iso8601)
  end

  it "renders created_at as iso8601" do
    message = build_message
    expect(described_class.new(message).as_json[:created_at]).to eq(message.created_at.iso8601)
  end
end
