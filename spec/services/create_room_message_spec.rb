require "rails_helper"

# CreateRoomMessage is the shared create pipeline for BOTH the UI composer and the
# JSON API. The per-channel allow_bots gate lives here precisely so a single guard
# covers every path: we reject the actor TYPE (a bot account), never the access path
# (a human with their own token stays bot=false and posts normally).
RSpec.describe CreateRoomMessage do
  let(:owner) { Account.create!(email: "owner@example.com", password: "password123", account_name: "owner") }
  let(:human) { Account.create!(email: "human@example.com", password: "password123", account_name: "human", bot: false) }
  let(:bot)   { Account.create!(email: "bot@example.com", password: "password123", account_name: "botto", bot: true) }
  let(:channel) { Channel.create!(name: "General", owner: owner, allow_bots: false) }
  let(:room) { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: human, display_name: "Human", role: :member)
    channel.memberships.create!(account: bot, display_name: "Botto", role: :member)
  end

  def build_message(author)
    room.messages.new(author: author, body: "hello")
  end

  describe "per-channel allow_bots gate (server-side, every path)" do
    it "rejects a bot author when the channel disallows bots, without persisting" do
      message = build_message(bot)

      expect(described_class.call(message: message, can_everyone: false)).to be(false)
      expect(message).not_to be_persisted
      expect(message.errors[:base]).to be_present
    end

    it "lets a human (bot=false) post in the SAME bot-free channel" do
      message = build_message(human)

      expect(described_class.call(message: message, can_everyone: false)).to be(true)
      expect(message).to be_persisted
    end

    it "lets a bot post when the channel allows bots" do
      channel.update!(allow_bots: true)
      message = build_message(bot)

      expect(described_class.call(message: message, can_everyone: false)).to be(true)
      expect(message).to be_persisted
    end
  end
end
