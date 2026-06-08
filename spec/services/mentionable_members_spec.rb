require "rails_helper"

# MentionableMembers powers the @-autocomplete. Beyond mirroring the recipient/auth
# boundary, it controls the VISIBILITY and ORDER of the collective options
# (@everyone / @here): they must never appear on a bare "@" (so the default action is
# never a mass-ping) and, when they do appear on a keyword prefix, they sit AFTER the
# people as ordinary rows — never pinned to the top.
RSpec.describe MentionableMembers do
  let(:author) { Account.create!(email: "author@example.com", password: "password123", account_name: "author") }
  let(:ella)   { Account.create!(email: "ella@example.com", password: "password123", account_name: "ella") }
  let(:henry)  { Account.create!(email: "henry@example.com", password: "password123", account_name: "henry") }
  let(:channel) { Channel.create!(name: "General", owner: author) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: author, display_name: "Author", role: :admin)
    channel.memberships.create!(account: ella, display_name: "Ella", role: :member)
    channel.memberships.create!(account: henry, display_name: "Henry", role: :member)
  end

  def suggest(query, can_everyone: true)
    described_class.for(messageable: room, query: query, except: author, can_everyone: can_everyone)
  end

  def names(suggestions) = suggestions.map(&:account_name)

  describe "collective visibility (@everyone / @here)" do
    it "returns NO collective option for a bare '@' (empty query) — people only" do
      result = suggest("")

      expect(names(result)).not_to include("everyone", "here")
      expect(result).to all(satisfy { |s| !s.collective? })
    end

    it "surfaces @everyone only when the query is a prefix of 'everyone'" do
      expect(names(suggest("e"))).to include("everyone")
      expect(names(suggest("ev"))).to include("everyone")
      expect(names(suggest("h"))).not_to include("everyone")
    end

    it "surfaces @here only when the query is a prefix of 'here'" do
      expect(names(suggest("h"))).to include("here")
      expect(names(suggest("he"))).to include("here")
      expect(names(suggest("e"))).not_to include("here")
    end

    it "withholds @everyone from a caller who may not fire it (but still offers @here)" do
      expect(names(suggest("e", can_everyone: false))).not_to include("everyone")
      expect(names(suggest("h", can_everyone: false))).to include("here")
    end
  end

  describe "ordering — collectives come AFTER people, never pinned to the top" do
    it "lists the matching person before the @everyone option" do
      result = suggest("e") # matches person 'ella' AND the 'everyone' keyword

      expect(names(result)).to include("ella", "everyone")
      expect(names(result).index("ella")).to be < names(result).index("everyone")
      expect(result.last).to be_collective # the collective is the trailing row
    end
  end

  describe "people filtering is unchanged" do
    it "matches members by their global account_name prefix" do
      expect(names(suggest("hen"))).to include("henry")
      expect(names(suggest("hen"))).not_to include("ella")
    end

    it "matches members by their per-channel display_name prefix too" do
      # 'Henry' (display_name) is found by the visible name, target stays the handle.
      expect(names(suggest("Hen"))).to include("henry")
    end

    it "excludes the caller (no self-mention)" do
      expect(names(suggest("auth"))).not_to include("author")
    end
  end

  describe "direct messages never offer collective mentions" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: author, other: ella).tap(&:call).conversation
    end

    it "returns no @everyone / @here even on a matching prefix" do
      result = described_class.for(messageable: conversation, query: "e", except: author, can_everyone: true)

      expect(names(result)).not_to include("everyone", "here")
    end
  end
end
