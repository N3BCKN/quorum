require "rails_helper"

# The reaction toggle endpoint: a single POST adds-or-removes the caller's reaction
# (one emoji per person), gated by MessagePolicy#react? (room/conversation access).
RSpec.describe "Reactions (toggle)", type: :request do
  let(:owner)    { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member)   { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:outsider) { Account.create!(account_name: "outsider", email: "outsider@example.com", password: "password123") }
  let(:channel)  { Channel.create!(name: "General", owner: owner) }
  let(:room)     { channel.rooms.create!(name: "Open") }
  let(:message)  { room.messages.create!(author: owner, body: "hi") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  describe "toggle behaviour" do
    before { sign_in(member) }

    it "adds the reaction on the first POST" do
      expect {
        post message_reactions_path(message), params: { emoji: "👍" }
      }.to change { message.reactions.count }.by(1)

      expect(message.reactions.where(account: member, emoji: "👍")).to exist
    end

    it "removes the same reaction on the second POST (toggle)" do
      post message_reactions_path(message), params: { emoji: "👍" }

      expect {
        post message_reactions_path(message), params: { emoji: "👍" }
      }.to change { message.reactions.count }.by(-1)

      expect(message.reactions.where(account: member, emoji: "👍")).not_to exist
    end

    it "ignores an emoji outside the curated allowlist" do
      expect {
        post message_reactions_path(message), params: { emoji: "🦄" }
      }.not_to change { message.reactions.count }
    end
  end

  describe "authorization (no access = no reaction)" do
    before { sign_in(outsider) }

    it "does not create a reaction for someone without room access" do
      expect {
        post message_reactions_path(message), params: { emoji: "👍" }
      }.not_to change { Reaction.count }
    end
  end
end
