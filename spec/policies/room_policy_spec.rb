require "rails_helper"

RSpec.describe RoomPolicy, type: :policy do
  let(:owner)     { Account.create!(email: "owner@example.com", password: "password123") }
  let(:admin)     { Account.create!(email: "admin@example.com", password: "password123") }
  let(:moderator) { Account.create!(email: "mod@example.com", password: "password123") }
  let(:member)    { Account.create!(email: "member@example.com", password: "password123") }
  let(:outsider)  { Account.create!(email: "outsider@example.com", password: "password123") }
  let(:channel)   { Channel.create!(name: "General", owner: owner) }

  let(:open_room) { channel.rooms.create!(name: "Open") }                  # min_role nil
  let(:mod_room)  { channel.rooms.create!(name: "Mods", min_role: :moderator) }
  let(:adm_room)  { channel.rooms.create!(name: "Admins", min_role: :admin) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
    channel.memberships.create!(account: moderator, display_name: "Mod", role: :moderator)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  def policy_for(account, room)
    described_class.new(room, account: account)
  end

  describe "#show? (room access by rank)" do
    it "lets any active member into an open room" do
      expect(policy_for(member, open_room).apply(:show?)).to be(true)
      expect(policy_for(moderator, open_room).apply(:show?)).to be(true)
    end

    it "denies a non-member even an open room" do
      expect(policy_for(outsider, open_room).apply(:show?)).to be(false)
    end

    context "moderator-gated room" do
      it "denies a plain member (below min_role)" do
        expect(policy_for(member, mod_room).apply(:show?)).to be(false)
      end

      it "allows a moderator and an admin" do
        expect(policy_for(moderator, mod_room).apply(:show?)).to be(true)
        expect(policy_for(admin, mod_room).apply(:show?)).to be(true)
      end
    end

    context "admin-gated room" do
      it "denies a moderator (below min_role)" do
        expect(policy_for(moderator, adm_room).apply(:show?)).to be(false)
      end

      it "allows an admin and the owner" do
        expect(policy_for(admin, adm_room).apply(:show?)).to be(true)
        expect(policy_for(owner, adm_room).apply(:show?)).to be(true)
      end
    end

    context "banned member" do
      let(:banned_admin) { Account.create!(email: "ba@example.com", password: "password123") }

      before do
        channel.memberships.create!(account: banned_admin, display_name: "BA", role: :admin, status: :banned)
      end

      it "is denied even an open room (and even with a clearing rank)" do
        expect(policy_for(banned_admin, open_room).apply(:show?)).to be(false)
        expect(policy_for(banned_admin, adm_room).apply(:show?)).to be(false)
      end
    end
  end

  describe "management rules" do
    %i[create? update? destroy? reorder? new? edit?].each do |rule|
      describe "##{rule}" do
        it "allows the owner and channel admins" do
          expect(policy_for(owner, open_room).apply(rule)).to be(true)
          expect(policy_for(admin, open_room).apply(rule)).to be(true)
        end

        it "denies moderators, members, outsiders" do
          expect(policy_for(moderator, open_room).apply(rule)).to be(false)
          expect(policy_for(member, open_room).apply(rule)).to be(false)
          expect(policy_for(outsider, open_room).apply(rule)).to be(false)
        end

        it "denies a banned admin" do
          banned_admin = Account.create!(email: "ba2@example.com", password: "password123")
          channel.memberships.create!(account: banned_admin, display_name: "BA", role: :admin, status: :banned)
          expect(policy_for(banned_admin, open_room).apply(rule)).to be(false)
        end
      end
    end
  end

  describe "archived channel is fully read-only (reversible)" do
    # create? is the public gate that delegates to the private manage? (room CRUD).
    it "freezes posting, room management, engagement and moderation — even for the owner" do
      channel.update!(archived_at: Time.current)

      %i[post? create? engage? moderate?].each do |rule|
        expect(policy_for(owner, open_room).apply(rule)).to be(false), "expected owner #{rule} to be false when archived"
        expect(policy_for(admin, open_room).apply(rule)).to be(false), "expected admin #{rule} to be false when archived"
      end
    end

    it "still allows reading (show?) an archived channel's room" do
      channel.update!(archived_at: Time.current)
      expect(policy_for(member, open_room).apply(:show?)).to be(true)
    end

    it "restores access after unarchiving (reversible)" do
      channel.update!(archived_at: Time.current)
      channel.update!(archived_at: nil)

      expect(policy_for(owner, open_room).apply(:post?)).to be(true)
      expect(policy_for(admin, open_room).apply(:create?)).to be(true)
    end
  end

  describe "#mention_everyone? (who may fire @everyone)" do
    it "allows the owner, channel admins, and moderators" do
      expect(policy_for(owner, open_room).apply(:mention_everyone?)).to be(true)
      expect(policy_for(admin, open_room).apply(:mention_everyone?)).to be(true)
      expect(policy_for(moderator, open_room).apply(:mention_everyone?)).to be(true)
    end

    it "denies a plain member" do
      expect(policy_for(member, open_room).apply(:mention_everyone?)).to be(false)
    end

    it "denies a non-member and a banned admin" do
      banned_admin = Account.create!(email: "bme@example.com", password: "password123")
      channel.memberships.create!(account: banned_admin, display_name: "BA", role: :admin, status: :banned)

      expect(policy_for(outsider, open_room).apply(:mention_everyone?)).to be(false)
      expect(policy_for(banned_admin, open_room).apply(:mention_everyone?)).to be(false)
    end

    it "denies even a leader when they can't enter the (restricted) room" do
      # show? gates it first: a moderator can't enter an admin-only room.
      expect(policy_for(moderator, adm_room).apply(:mention_everyone?)).to be(false)
    end
  end

  describe "relation_scope (sidebar listing)" do
    before { open_room; mod_room; adm_room } # materialize

    def scoped_for(account)
      RoomPolicy.new(nil, account: account)
                .apply_scope(channel.rooms, type: :active_record_relation, scope_options: { channel: channel })
    end

    it "shows a member only rooms their rank can enter" do
      expect(scoped_for(member)).to contain_exactly(open_room)
    end

    it "shows a moderator open + moderator rooms" do
      expect(scoped_for(moderator)).to contain_exactly(open_room, mod_room)
    end

    it "shows an admin every room, ordered by position" do
      expect(scoped_for(admin)).to eq([ open_room, mod_room, adm_room ])
    end

    it "shows a non-member nothing" do
      expect(scoped_for(outsider)).to be_empty
    end
  end

  # THREADS-API drift guard (M1): the read API gates a room's message history through TWO
  # implementations of the same rule — RoomPolicy#show? (controller #index) and the SQL
  # Message.searchable_by scope (#show / #replies). Both must encode "active, non-banned
  # membership whose rank clears min_role" identically, or a (thread) message could be
  # readable via one path but not the other. This pins them together across the access
  # matrix so a future change to ban/min_role semantics can't let the two drift apart.
  describe "agreement with Message.searchable_by (room read boundary)" do
    let(:banned_admin) { Account.create!(email: "ba-search@example.com", password: "password123") }

    before { channel.memberships.create!(account: banned_admin, display_name: "BA", role: :admin, status: :banned) }

    def message_in(room)
      message = room.messages.new(author: owner, body: "boundary")
      message.save!(validate: false)
      message
    end

    def searchable?(account, message)
      Message.searchable_by(account).where(id: message.id).exists?
    end

    %i[open_room mod_room adm_room].each do |room_name|
      context "in #{room_name}" do
        %i[owner admin moderator member outsider banned_admin].each do |account_name|
          it "searchable_by agrees with #show? for #{account_name}" do
            room    = public_send(room_name)
            account = public_send(account_name)
            message = message_in(room)

            expect(searchable?(account, message)).to eq(policy_for(account, room).apply(:show?))
          end
        end
      end
    end
  end
end
