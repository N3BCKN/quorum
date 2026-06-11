# Redeems an invitation token into an ACTIVE :member Membership.
#
# This is the ONLY path into a private Channel (JoinChannel refuses private
# channels; ChannelPolicy hides them from search). It is therefore the security
# gatekeeper — every check below is load-bearing:
#   - lookup is by digest only (the raw token never has to equal a stored secret),
#   - an invite can never grant more than :member (no role is ever read),
#   - an invite can never bypass a ban (banned membership => refused),
#   - an email invite is scoped to its exact (normalized) address,
#   - the use-cap is enforced with a single atomic UPDATE, race-safe under
#     concurrent redemptions.
#
# display_name defaults from the account's identity but is a per-channel value,
# distinct from Account#account_name (the hard naming rule).
class AcceptInvitation
  include EnforcesChannelLimit

  attr_reader :invitation, :membership, :error

  def initialize(token:, account:)
    @token = token
    @account = account
  end

  def call
    @invitation = Invitation.find_by(token_digest: Invitation.digest_for(@token))

    unless @invitation
      @error = "This invitation is invalid."
      return false
    end

    unless @invitation.redeemable?
      @error = @invitation.expired? ? "This invitation has expired." : "This invitation has already been used up."
      return false
    end

    if @invitation.email_invite? && @invitation.email != @account.email
      @error = "This invitation was sent to #{@invitation.email}. Sign in with that address to accept it."
      return false
    end

    channel = @invitation.channel

    if channel.memberships.status_banned.exists?(account_id: @account.id)
      @error = "You are banned from this channel."
      return false
    end

    # Re-accepting as an already-active member is a harmless no-op — never burn a use.
    existing = active_membership(channel)
    if existing
      @membership = existing
      return true
    end

    # After the existing-member no-op, before consuming a use: a blocked join must
    # never burn an invitation use.
    if channel_limit_reached?(@account)
      @error = LIMIT_MESSAGE
      return false
    end

    Invitation.transaction do
      # Atomic, race-safe consume: only succeeds while a use remains. If a
      # concurrent redemption took the last use, claimed == 0 and we bail.
      claimed = Invitation.where(id: @invitation.id)
                          .where("uses_count < max_uses")
                          .update_all("uses_count = uses_count + 1")

      if claimed.zero?
        @error = "This invitation has already been used up."
        raise ActiveRecord::Rollback
      end

      @membership = channel.memberships.create!(
        account: @account,
        display_name: default_display_name,
        role: :member,
        status: :active,
        joined_at: Time.current
      )

      # accepted_* identify the single redeemer — meaningful only for single-use
      # email invites; left null for multi-use links.
      if @invitation.max_uses == 1
        @invitation.update!(accepted_at: Time.current, accepted_by: @account)
      end
    end

    @membership.present? && @error.nil?
  rescue ActiveRecord::RecordNotUnique
    # Two concurrent FIRST-time redemptions by the same account both passed the
    # already-active check above, then both tried to insert; the unique
    # (account_id, channel_id) index rejected the loser. Its transaction (and the
    # use it incremented) rolled back, so the winner's row is the source of truth.
    # Resolve idempotently to that row instead of surfacing a 500.
    @error = nil
    @membership = active_membership(channel)
    @error = "Could not accept this invitation." if @membership.nil?
    @membership.present?
  end

  private

  def active_membership(channel)
    channel.memberships.status_active.find_by(account_id: @account.id)
  end

  def default_display_name
    @account.account_name.presence || @account.email.split("@").first
  end
end
