require "rails_helper"

RSpec.describe CreateInvitation do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "Secret", owner: owner, visibility: :private) }

  describe "link mode" do
    it "creates a multi-use link invite and sends no email" do
      service = CreateInvitation.new(channel: channel, inviter: owner, max_uses: 10)

      expect {
        expect(service.call).to be(true)
      }.not_to have_enqueued_mail(InvitationMailer, :channel_invite)

      invitation = service.invitation
      expect(invitation).to be_persisted
      expect(invitation.email).to be_nil
      expect(invitation.max_uses).to eq(10)
      expect(invitation.shareable_token).to eq(service.raw_token)
    end
  end

  describe "email mode" do
    it "creates a single-use scoped invite and enqueues mail on the :mailers queue" do
      service = CreateInvitation.new(channel: channel, inviter: owner, email: "friend@example.com")

      expect {
        expect(service.call).to be(true)
      }.to have_enqueued_mail(InvitationMailer, :channel_invite).on_queue(:mailers)

      invitation = service.invitation
      expect(invitation).to be_persisted
      expect(invitation.email).to eq("friend@example.com")
      expect(invitation.max_uses).to eq(1)
      expect(invitation.shareable_token).to be_nil # raw token never stored for email invites
    end
  end
end
