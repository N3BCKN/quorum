require "rails_helper"

RSpec.describe MessagePolicy, type: :policy do
  let(:owner)        { Account.create!(email: "owner@example.com", password: "password123") }
  let(:admin)        { Account.create!(email: "admin@example.com", password: "password123") }
  let(:moderator)    { Account.create!(email: "mod@example.com", password: "password123") }
  let(:member)       { Account.create!(email: "member@example.com", password: "password123") }
  let(:other_member) { Account.create!(email: "other@example.com", password: "password123") }
  let(:outsider)     { Account.create!(email: "outsider@example.com", password: "password123") }
  let(:channel)      { Channel.create!(name: "General", owner: owner) }

  let(:open_room) { channel.rooms.create!(name: "Open") }                  # min_role nil
  let(:mod_room)  { channel.rooms.create!(name: "Mods", min_role: :moderator) }
  # post_policy is orthogonal to min_role: these rooms stay open to enter.
  let(:restricted_room) { channel.rooms.create!(name: "Ann", post_policy: :restricted) }
  let(:locked_room)     { channel.rooms.create!(name: "Closed", post_policy: :locked) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
    channel.memberships.create!(account: moderator, display_name: "Mod", role: :moderator)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
    channel.memberships.create!(account: other_member, display_name: "Other", role: :member)
  end

  def message_in(room, author: member, persisted: false)
    message = room.messages.new(author: author, body: "hi")
    message.save!(validate: false) if persisted
    message
  end

  def policy_for(account, message)
    described_class.new(message, account: account)
  end

  describe "#create? (mirrors room access)" do
    it "allows an active member in an open room" do
      expect(policy_for(member, message_in(open_room)).apply(:create?)).to be(true)
    end

    it "denies a non-member" do
      expect(policy_for(outsider, message_in(open_room)).apply(:create?)).to be(false)
    end

    it "denies a member whose rank is below the room's min_role" do
      expect(policy_for(member, message_in(mod_room)).apply(:create?)).to be(false)
    end

    it "allows a moderator in a moderator-gated room" do
      expect(policy_for(moderator, message_in(mod_room)).apply(:create?)).to be(true)
    end

    it "denies a banned member even in an open room" do
      banned = Account.create!(email: "banned@example.com", password: "password123")
      channel.memberships.create!(account: banned, display_name: "Banned", role: :admin, status: :banned)
      expect(policy_for(banned, message_in(open_room)).apply(:create?)).to be(false)
    end

    context "in a restricted (announcement) room" do
      it "denies a plain member posting" do
        expect(policy_for(member, message_in(restricted_room)).apply(:create?)).to be(false)
      end

      it "allows channel leadership (moderator/admin/owner) to post" do
        expect(policy_for(moderator, message_in(restricted_room)).apply(:create?)).to be(true)
        expect(policy_for(admin, message_in(restricted_room)).apply(:create?)).to be(true)
        expect(policy_for(owner, message_in(restricted_room)).apply(:create?)).to be(true)
      end
    end

    context "in a locked (closed) room" do
      it "denies everyone — member, moderator, admin, and owner" do
        [ member, moderator, admin, owner ].each do |account|
          expect(policy_for(account, message_in(locked_room)).apply(:create?)).to be(false)
        end
      end
    end

    context "in a conversation (DM — post_policy does not apply)" do
      let(:participant) { Account.create!(email: "cp@example.com", password: "password123") }
      let(:stranger)    { Account.create!(email: "cs@example.com", password: "password123") }
      let(:conversation) do
        convo = Conversation.create!(kind: :group)
        convo.conversation_participants.create!(account: participant)
        convo
      end

      def dm_message
        message = conversation.messages.new(author: participant, body: "hi")
        message.save!(validate: false)
        message
      end

      it "allows a participant and denies a non-participant" do
        expect(policy_for(participant, dm_message).apply(:create?)).to be(true)
        expect(policy_for(stranger, dm_message).apply(:create?)).to be(false)
      end
    end
  end

  describe "post_policy effect on engagement (react / update / destroy)" do
    it "react?: a member may react in restricted but NOT in locked" do
      expect(policy_for(member, message_in(restricted_room)).apply(:react?)).to be(true)
      expect(policy_for(member, message_in(locked_room)).apply(:react?)).to be(false)
    end

    it "update?: an author may edit own in restricted but NOT in locked" do
      restricted_msg = message_in(restricted_room, author: member, persisted: true)
      locked_msg     = message_in(locked_room, author: member, persisted: true)
      expect(policy_for(member, restricted_msg).apply(:update?)).to be(true)
      expect(policy_for(member, locked_msg).apply(:update?)).to be(false)
    end

    it "destroy?: in locked, an author CANNOT self-delete but leadership still moderates" do
      locked_msg = message_in(locked_room, author: member, persisted: true)
      expect(policy_for(member, locked_msg).apply(:destroy?)).to be(false)
      expect(policy_for(moderator, locked_msg).apply(:destroy?)).to be(true)
      expect(policy_for(admin, locked_msg).apply(:destroy?)).to be(true)
      expect(policy_for(owner, locked_msg).apply(:destroy?)).to be(true)
    end

    it "destroy?: in restricted, author + leadership delete as usual" do
      restricted_msg = message_in(restricted_room, author: member, persisted: true)
      expect(policy_for(member, restricted_msg).apply(:destroy?)).to be(true)
      expect(policy_for(moderator, restricted_msg).apply(:destroy?)).to be(true)
    end
  end

  describe "#react? (mirrors room/conversation access)" do
    it "allows an active member in an open room" do
      expect(policy_for(member, message_in(open_room)).apply(:react?)).to be(true)
    end

    it "denies a non-member" do
      expect(policy_for(outsider, message_in(open_room)).apply(:react?)).to be(false)
    end

    it "denies a member whose rank is below the room's min_role" do
      expect(policy_for(member, message_in(mod_room)).apply(:react?)).to be(false)
    end

    it "denies a banned member even in an open room" do
      banned = Account.create!(email: "banned2@example.com", password: "password123")
      channel.memberships.create!(account: banned, display_name: "Banned2", role: :admin, status: :banned)
      expect(policy_for(banned, message_in(open_room)).apply(:react?)).to be(false)
    end

    context "in a conversation (DM)" do
      let(:participant) { Account.create!(email: "p@example.com", password: "password123") }
      let(:stranger)    { Account.create!(email: "s@example.com", password: "password123") }
      # Group kind avoids the direct-only participants_key; ConversationPolicy#show?
      # only checks participation, which is what react? delegates to.
      let(:conversation) do
        convo = Conversation.create!(kind: :group)
        convo.conversation_participants.create!(account: participant)
        convo
      end

      def dm_message
        message = conversation.messages.new(author: participant, body: "hi")
        message.save!(validate: false)
        message
      end

      it "allows a participant to react" do
        expect(policy_for(participant, dm_message).apply(:react?)).to be(true)
      end

      it "denies a non-participant" do
        expect(policy_for(stranger, dm_message).apply(:react?)).to be(false)
      end
    end
  end

  describe "#destroy? (author or channel moderator/admin)" do
    it "lets the author delete their own message" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(member, message).apply(:destroy?)).to be(true)
    end

    it "denies another plain member deleting someone else's message" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(other_member, message).apply(:destroy?)).to be(false)
    end

    it "lets a moderator delete any message" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(moderator, message).apply(:destroy?)).to be(true)
    end

    it "lets a channel admin and the owner delete any message" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(admin, message).apply(:destroy?)).to be(true)
      expect(policy_for(owner, message).apply(:destroy?)).to be(true)
    end

    it "denies an outsider (no room access) even as message author would not apply" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(outsider, message).apply(:destroy?)).to be(false)
    end

    context "in a conversation (DM — author-only, no roles)" do
      let(:participant)       { Account.create!(email: "dp1@example.com", password: "password123") }
      let(:other_participant) { Account.create!(email: "dp2@example.com", password: "password123") }
      let(:conversation) do
        convo = Conversation.create!(kind: :group)
        convo.conversation_participants.create!(account: participant)
        convo.conversation_participants.create!(account: other_participant)
        convo
      end

      def dm_message(author: participant)
        message = conversation.messages.new(author: author, body: "hi")
        message.save!(validate: false)
        message
      end

      it "lets the author delete their own DM" do
        expect(policy_for(participant, dm_message).apply(:destroy?)).to be(true)
      end

      it "denies the other participant deleting someone else's DM (and never raises on Conversation)" do
        message = dm_message(author: participant)
        expect { policy_for(other_participant, message).apply(:destroy?) }.not_to raise_error
        expect(policy_for(other_participant, message).apply(:destroy?)).to be(false)
      end
    end
  end

  describe "#pin? (shared, moderated — room: mod/admin/owner; DM: any participant)" do
    it "denies a plain member pinning in a room (even their own message)" do
      own = message_in(open_room, author: member, persisted: true)
      expect(policy_for(member, own).apply(:pin?)).to be(false)
    end

    it "allows a moderator, admin, and owner to pin in a room" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(moderator, message).apply(:pin?)).to be(true)
      expect(policy_for(admin, message).apply(:pin?)).to be(true)
      expect(policy_for(owner, message).apply(:pin?)).to be(true)
    end

    it "denies an outsider with no room access" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(outsider, message).apply(:pin?)).to be(false)
    end

    it "denies pinning a deleted message even for a moderator" do
      message = message_in(open_room, author: member, persisted: true)
      message.update_column(:deleted_at, Time.current)
      expect(policy_for(moderator, message).apply(:pin?)).to be(false)
    end

    context "in a conversation (DM — no roles, any participant may pin)" do
      let(:participant)       { Account.create!(email: "pp1@example.com", password: "password123") }
      let(:other_participant) { Account.create!(email: "pp2@example.com", password: "password123") }
      let(:stranger)          { Account.create!(email: "ps@example.com", password: "password123") }
      let(:conversation) do
        convo = Conversation.create!(kind: :group)
        convo.conversation_participants.create!(account: participant)
        convo.conversation_participants.create!(account: other_participant)
        convo
      end

      def dm_message
        message = conversation.messages.new(author: participant, body: "hi")
        message.save!(validate: false)
        message
      end

      it "allows either participant and denies a non-participant" do
        expect(policy_for(participant, dm_message).apply(:pin?)).to be(true)
        expect(policy_for(other_participant, dm_message).apply(:pin?)).to be(true)
        expect(policy_for(stranger, dm_message).apply(:pin?)).to be(false)
      end
    end
  end

  describe "#save? (private bookmark — anyone who can read the message)" do
    it "allows any active member who can read the room" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(other_member, message).apply(:save?)).to be(true)
    end

    it "denies a member whose rank is below the room's min_role (cannot read it)" do
      message = message_in(mod_room, author: moderator, persisted: true)
      expect(policy_for(member, message).apply(:save?)).to be(false)
    end

    it "denies an outsider with no room access" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(outsider, message).apply(:save?)).to be(false)
    end

    it "still allows saving in a locked room (locked is read-only, not unreadable)" do
      message = message_in(locked_room, author: member, persisted: true)
      expect(policy_for(member, message).apply(:save?)).to be(true)
    end
  end

  describe "#update? (author-only — never a moderator/admin)" do
    it "lets the author edit their own message" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(member, message).apply(:update?)).to be(true)
    end

    it "denies another member editing someone else's message" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(other_member, message).apply(:update?)).to be(false)
    end

    it "denies a moderator/admin/owner editing someone else's words" do
      message = message_in(open_room, author: member, persisted: true)
      expect(policy_for(moderator, message).apply(:update?)).to be(false)
      expect(policy_for(admin, message).apply(:update?)).to be(false)
      expect(policy_for(owner, message).apply(:update?)).to be(false)
    end

    it "denies editing an already-deleted message even for the author" do
      message = message_in(open_room, author: member, persisted: true)
      message.update_column(:deleted_at, Time.current)
      expect(policy_for(member, message).apply(:update?)).to be(false)
    end
  end
end
