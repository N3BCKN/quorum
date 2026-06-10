require "rails_helper"

RSpec.describe TypingChannel, type: :channel do
  let(:owner)    { Account.create!(email: "owner@example.com", password: "password123") }
  let(:member)   { Account.create!(email: "member@example.com", password: "password123") }
  let(:banned)   { Account.create!(email: "banned@example.com", password: "password123") }
  let(:outsider) { Account.create!(email: "outsider@example.com", password: "password123") }

  let(:channel)   { Channel.create!(name: "General", owner: owner) }
  let(:open_room) { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member, status: :active)
    channel.memberships.create!(account: banned, display_name: "Banned", role: :member, status: :banned)
  end

  describe "room subscription (only authorized stream)" do
    it "lets an active member subscribe to the room's typing stream" do
      stub_connection(current_account: member)
      subscribe(room_id: open_room.id)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_from("room:#{open_room.id}:typing")
    end

    it "rejects a banned member" do
      stub_connection(current_account: banned)
      subscribe(room_id: open_room.id)

      expect(subscription).to be_rejected
    end

    it "rejects a non-member" do
      stub_connection(current_account: outsider)
      subscribe(room_id: open_room.id)

      expect(subscription).to be_rejected
    end

    it "rejects a non-existent room" do
      stub_connection(current_account: member)
      subscribe(room_id: 0)

      expect(subscription).to be_rejected
    end
  end

  describe "room typing signal" do
    before do
      stub_connection(current_account: member)
      subscribe(room_id: open_room.id)
    end

    it "broadcasts the typing signal with the per-channel display_name" do
      expect { perform(:typing) }
        .to have_broadcasted_to("room:#{open_room.id}:typing")
        .with(hash_including("type" => "typing", "account_id" => member.id, "name" => "Member"))
    end

    it "throttles back-to-back typing pulses to a single broadcast" do
      expect do
        perform(:typing)
        perform(:typing)
      end.to have_broadcasted_to("room:#{open_room.id}:typing").exactly(1).times
    end

    it "broadcasts an un-throttled stop signal" do
      expect { perform(:stopped) }
        .to have_broadcasted_to("room:#{open_room.id}:typing")
        .with(hash_including("type" => "stopped", "account_id" => member.id))
    end
  end

  describe "conversation subscription and signal" do
    let(:alice) { Account.create!(email: "alice@example.com", password: "password123", account_name: "alice") }
    let(:bob)   { Account.create!(email: "bob@example.com", password: "password123") }

    let(:conversation) do
      FindOrCreateDirectConversation.new(account: alice, other: bob).tap(&:call).conversation
    end

    it "lets a participant subscribe to the conversation's typing stream" do
      stub_connection(current_account: alice)
      subscribe(conversation_id: conversation.id)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_from("conversation:#{conversation.id}:typing")
    end

    it "rejects a non-participant" do
      stub_connection(current_account: outsider)
      subscribe(conversation_id: conversation.id)

      expect(subscription).to be_rejected
    end

    it "broadcasts the typing signal with the global account_name" do
      stub_connection(current_account: alice)
      subscribe(conversation_id: conversation.id)

      expect { perform(:typing) }
        .to have_broadcasted_to("conversation:#{conversation.id}:typing")
        .with(hash_including("type" => "typing", "account_id" => alice.id, "name" => "alice"))
    end
  end
end
