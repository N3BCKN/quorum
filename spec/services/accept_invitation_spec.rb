require "rails_helper"

RSpec.describe AcceptInvitation do
  let(:owner)    { Account.create!(email: "owner@example.com", password: "password123") }
  let(:invitee)  { Account.create!(email: "invitee@example.com", password: "password123") }
  let(:channel)  { Channel.create!(name: "Secret", owner: owner, visibility: :private) }

  before do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
  end

  def issue_link(**overrides)
    invitation, raw = Invitation.issue(channel: channel, inviter: owner, **overrides)
    invitation.save!
    [ invitation, raw ]
  end

  def issue_email(email:)
    invitation, raw = Invitation.issue(channel: channel, inviter: owner, email: email)
    invitation.save!
    [ invitation, raw ]
  end

  describe "a valid token" do
    it "creates an active member membership in the invitation's channel" do
      _invitation, raw = issue_link

      service = AcceptInvitation.new(token: raw, account: invitee)
      expect(service.call).to be(true)

      membership = service.membership
      expect(membership).to be_persisted
      expect(membership.channel).to eq(channel)
      expect(membership.account).to eq(invitee)
      expect(membership).to be_member
      expect(membership).to be_status_active
      expect(membership.display_name).to eq("invitee") # default from email local-part
    end

    it "consumes one use of a link invite" do
      invitation, raw = issue_link(max_uses: 3)
      AcceptInvitation.new(token: raw, account: invitee).call
      expect(invitation.reload.uses_count).to eq(1)
    end

    it "records the redeemer on a single-use email invite" do
      invitation, raw = issue_email(email: invitee.email)
      AcceptInvitation.new(token: raw, account: invitee).call
      invitation.reload
      expect(invitation.accepted_by).to eq(invitee)
      expect(invitation.accepted_at).to be_present
    end
  end

  describe "rejection" do
    it "rejects an unknown token" do
      service = AcceptInvitation.new(token: "nonsense", account: invitee)
      expect(service.call).to be(false)
      expect(service.error).to match(/invalid/i)
      expect(channel.memberships.find_by(account: invitee)).to be_nil
    end

    it "rejects an expired token" do
      invitation, raw = issue_link
      invitation.update!(expires_at: 1.hour.ago)
      service = AcceptInvitation.new(token: raw, account: invitee)
      expect(service.call).to be(false)
      expect(service.error).to match(/expired/i)
    end

    it "rejects a used-up token" do
      invitation, raw = issue_link(max_uses: 1)
      invitation.update!(uses_count: 1)
      service = AcceptInvitation.new(token: raw, account: invitee)
      expect(service.call).to be(false)
      expect(service.error).to match(/used up/i)
    end

    it "rejects a banned account (no ban bypass)" do
      channel.memberships.create!(account: invitee, display_name: "Banned", role: :member, status: :banned)
      _invitation, raw = issue_link
      service = AcceptInvitation.new(token: raw, account: invitee)
      expect(service.call).to be(false)
      expect(service.error).to match(/banned/i)
    end

    it "rejects an email invite redeemed by a different address" do
      _invitation, raw = issue_email(email: "someone-else@example.com")
      service = AcceptInvitation.new(token: raw, account: invitee)
      expect(service.call).to be(false)
      expect(service.error).to match(/sent to someone-else@example.com/i)
      expect(channel.memberships.find_by(account: invitee)).to be_nil
    end
  end

  describe "scoping to the token's own channel" do
    it "only ever creates membership in the invitation's channel" do
      other = Channel.create!(name: "Other Secret", owner: owner, visibility: :private)
      _invitation, raw = issue_link

      AcceptInvitation.new(token: raw, account: invitee).call

      expect(channel.memberships.exists?(account: invitee)).to be(true)
      expect(other.memberships.exists?(account: invitee)).to be(false)
    end
  end

  describe "idempotency" do
    it "is a no-op for an already-active member and does not burn a use" do
      invitation, raw = issue_link(max_uses: 5)
      first = AcceptInvitation.new(token: raw, account: invitee)
      expect(first.call).to be(true)
      expect(invitation.reload.uses_count).to eq(1)

      second = AcceptInvitation.new(token: raw, account: invitee)
      expect(second.call).to be(true)
      expect(invitation.reload.uses_count).to eq(1) # unchanged
      expect(channel.memberships.where(account: invitee).count).to eq(1)
    end
  end

  describe "concurrent first-time redemption (insert race)" do
    it "resolves idempotently to the winner instead of raising when the unique index rejects the insert" do
      invitation, raw = issue_link(max_uses: 5)
      service = AcceptInvitation.new(token: raw, account: invitee)

      # The concurrent winner's row — what the loser must resolve to.
      winner = channel.memberships.create!(account: invitee, display_name: "invitee", role: :member, status: :active)

      # Simulate the TOCTOU window: the pre-transaction idempotency check misses
      # (returns nil), but by the time we INSERT, the winner has committed, so the
      # (account_id, channel_id) unique index rejects our row. The rescue lookup
      # then finds the winner.
      allow(service).to receive(:active_membership).and_return(nil, winner)
      allow_any_instance_of(ActiveRecord::Associations::CollectionProxy)
        .to receive(:create!).and_raise(ActiveRecord::RecordNotUnique, "duplicate key")

      expect(service.call).to be(true)
      expect(service.membership).to eq(winner)
      expect(service.error).to be_nil
      expect(invitation.reload.uses_count).to eq(0) # the loser's increment rolled back
    end
  end

  describe "grants no rank above member" do
    it "always creates a member, never moderator/admin" do
      _invitation, raw = issue_link
      AcceptInvitation.new(token: raw, account: invitee).call
      expect(channel.memberships.find_by(account: invitee).role).to eq("member")
    end
  end
end
