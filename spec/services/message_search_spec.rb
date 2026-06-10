require "rails_helper"

# The security contract of search: results are bounded to what the account may
# READ (Message.searchable_by) and never leak content/existence from rooms or DMs
# outside that boundary, nor surface soft-deleted messages.
RSpec.describe MessageSearch, type: :service do
  let(:me)    { Account.create!(email: "me@example.com", password: "password123", account_name: "me") }
  let(:other) { Account.create!(email: "other@example.com", password: "password123", account_name: "other") }
  let(:owner) { Account.create!(email: "owner@example.com", password: "password123", account_name: "owner") }

  let(:channel) { Channel.create!(name: "General", owner: owner) }

  def search(query = "alpha", account: me)
    described_class.new(account: account, query: query).call.messages
  end

  describe "room access" do
    it "returns a hit in an open room the account actively belongs to" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
      room = channel.rooms.create!(name: "open")
      message = room.messages.create!(author: me, body: "alpha bravo")

      expect(search).to include(message)
    end

    it "excludes a message in a room whose channel the account is not a member of" do
      channel.memberships.create!(account: other, display_name: "Other", role: :member)
      room = channel.rooms.create!(name: "open")
      message = room.messages.create!(author: other, body: "alpha bravo")

      expect(search).not_to include(message)
    end

    it "excludes a message in a restricted room when the account's role is below min_role" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
      channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
      room = channel.rooms.create!(name: "leads", min_role: :moderator)
      message = room.messages.create!(author: owner, body: "alpha bravo")

      expect(search).not_to include(message)
    end

    it "includes a restricted-room hit when the account's role clears min_role" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :admin)
      room = channel.rooms.create!(name: "leads", min_role: :moderator)
      message = room.messages.create!(author: me, body: "alpha bravo")

      expect(search).to include(message)
    end

    it "returns no room results for a banned membership" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :member, status: :banned)
      room = channel.rooms.create!(name: "open")
      message = room.messages.create!(author: owner, body: "alpha bravo")

      expect(search).not_to include(message)
    end
  end

  describe "DM access" do
    def direct_conversation(account_a, account_b)
      conversation = Conversation.create!(kind: :direct,
                                          participants_key: Conversation.participants_key_for(account_a, account_b))
      conversation.conversation_participants.create!(account: account_a)
      conversation.conversation_participants.create!(account: account_b)
      conversation
    end

    it "returns a hit from the account's own conversation" do
      conversation = direct_conversation(me, other)
      message = conversation.messages.create!(author: other, body: "alpha bravo")

      expect(search).to include(message)
    end

    it "excludes a message from a conversation the account is not part of" do
      conversation = direct_conversation(other, owner)
      message = conversation.messages.create!(author: other, body: "alpha bravo")

      expect(search).not_to include(message)
    end
  end

  describe "scope (this room / conversation)" do
    it "returns only hits from the scoped room, not other accessible rooms" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
      here  = channel.rooms.create!(name: "here")
      there = channel.rooms.create!(name: "there")
      in_scope     = here.messages.create!(author: me, body: "alpha bravo")
      out_of_scope = there.messages.create!(author: me, body: "alpha charlie")

      results = described_class.new(account: me, query: "alpha", scope: here).call.messages

      expect(results).to include(in_scope)
      expect(results).not_to include(out_of_scope)
    end

    it "still respects the access boundary when scoped to an inaccessible room" do
      # `me` is NOT a member of this channel; even an explicit room scope can't widen.
      channel.memberships.create!(account: other, display_name: "Other", role: :member)
      forbidden = channel.rooms.create!(name: "secret")
      forbidden.messages.create!(author: other, body: "alpha bravo")

      results = described_class.new(account: me, query: "alpha", scope: forbidden).call.messages

      expect(results).to be_empty
    end
  end

  describe "filtering" do
    it "excludes soft-deleted messages even when accessible and matching" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
      room = channel.rooms.create!(name: "open")
      message = room.messages.create!(author: me, body: "alpha bravo")
      message.soft_delete!

      expect(search).not_to include(message)
    end

    it "never matches a body-less (voice/image) message" do
      channel.memberships.create!(account: me, display_name: "Me Here", role: :member)
      room = channel.rooms.create!(name: "open")
      message = room.messages.build(author: me, body: nil)
      message.save!(validate: false) # bypass body-or-attachment validation for the NULL-body case

      expect(search).not_to include(message)
    end

    it "returns an empty result for a blank query without hitting the DB" do
      result = described_class.new(account: me, query: "   ").call

      expect(result.messages).to be_empty
      expect(result.has_more).to be(false)
    end
  end
end
