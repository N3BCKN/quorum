require "rails_helper"

RSpec.describe Invitation, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "Secret", owner: owner, visibility: :private) }

  def link_invitation(**overrides)
    invitation, = Invitation.issue(channel: channel, inviter: owner, **overrides)
    invitation
  end

  describe "validations" do
    it "is valid as a link invite" do
      expect(link_invitation).to be_valid
    end

    it "requires a token_digest" do
      invitation = link_invitation
      invitation.token_digest = nil
      expect(invitation).not_to be_valid
      expect(invitation.errors[:token_digest]).to be_present
    end

    it "requires an expires_at" do
      invitation = link_invitation
      invitation.expires_at = nil
      expect(invitation).not_to be_valid
      expect(invitation.errors[:expires_at]).to be_present
    end

    it "requires max_uses >= 1" do
      invitation = link_invitation(max_uses: 5)
      invitation.max_uses = 0
      expect(invitation).not_to be_valid
      expect(invitation.errors[:max_uses]).to be_present
    end

    it "rejects a malformed email" do
      invitation = link_invitation
      invitation.email = "not-an-email"
      expect(invitation).not_to be_valid
      expect(invitation.errors[:email]).to be_present
    end

    it "forces an email invite to be single-use" do
      invitation, = Invitation.issue(channel: channel, inviter: owner, email: "x@example.com")
      invitation.max_uses = 5
      expect(invitation).not_to be_valid
      expect(invitation.errors[:max_uses]).to be_present
    end
  end

  describe "token uniqueness" do
    it "enforces a unique token_digest at the DB level" do
      first = link_invitation
      first.save!
      dup = link_invitation
      dup.token_digest = first.token_digest
      expect { dup.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "email-invite single-use DB constraint" do
    it "rejects a multi-use email invite even when model validation is bypassed" do
      invitation, = Invitation.issue(channel: channel, inviter: owner, email: "x@example.com")
      invitation.max_uses = 5
      expect { invitation.save!(validate: false) }.to raise_error(ActiveRecord::StatementInvalid, /invitations_email_single_use/)
    end
  end

  describe ".issue" do
    it "builds a multi-use link invite with a stored shareable_token" do
      invitation, raw = Invitation.issue(channel: channel, inviter: owner, max_uses: 10)
      expect(invitation.email).to be_nil
      expect(invitation.max_uses).to eq(10)
      expect(invitation.shareable_token).to eq(raw)
      expect(invitation.token_digest).to eq(Invitation.digest_for(raw))
    end

    it "builds a single-use email invite without a stored raw token" do
      invitation, raw = Invitation.issue(channel: channel, inviter: owner, email: "Friend@Example.com ")
      expect(invitation.email).to eq("friend@example.com") # normalized
      expect(invitation.max_uses).to eq(1)
      expect(invitation.shareable_token).to be_nil
      expect(invitation.token_digest).to eq(Invitation.digest_for(raw))
    end

    it "defaults expiry into the future" do
      invitation = link_invitation
      expect(invitation.expires_at).to be > Time.current
    end
  end

  describe "shareable_token encryption at rest" do
    it "decrypts transparently but never stores the raw token in plaintext" do
      invitation, raw = Invitation.issue(channel: channel, inviter: owner, max_uses: 5)
      invitation.save!

      # Transparent decrypt on load.
      expect(invitation.reload.shareable_token).to eq(raw)

      # The column value on disk is ciphertext, not the raw redeemable token.
      stored = Invitation.connection.select_value(
        Invitation.sanitize_sql_array([ "SELECT shareable_token FROM invitations WHERE id = ?", invitation.id ])
      )
      expect(stored).to be_present
      expect(stored).not_to eq(raw)
      expect(stored).not_to include(raw)
    end
  end

  describe "redeemable state" do
    it "is redeemable when fresh" do
      expect(link_invitation).to be_redeemable
    end

    it "is expired once past expires_at" do
      invitation = link_invitation
      invitation.expires_at = 1.hour.ago
      expect(invitation).to be_expired
      expect(invitation).not_to be_redeemable
    end

    it "is exhausted once uses reach the cap" do
      invitation = link_invitation(max_uses: 2)
      invitation.uses_count = 2
      expect(invitation).to be_exhausted
      expect(invitation).not_to be_redeemable
    end
  end
end
