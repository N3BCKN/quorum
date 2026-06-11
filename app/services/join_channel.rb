# Joins an Account to a PUBLIC Channel as an active member.
# Private channels are join-by-invitation only (not in this slice) => refused here.
#
# display_name defaults from the account's identity but is a per-channel value,
# distinct from Account#account_name (the hard naming rule). It is editable.
class JoinChannel
  include EnforcesChannelLimit

  attr_reader :membership, :error

  def initialize(account:, channel:, display_name: nil)
    @account = account
    @channel = channel
    @display_name = display_name
  end

  def call
    unless @channel.visibility_public?
      @error = "This channel is invite-only."
      return false
    end

    if @channel.memberships.status_banned.exists?(account_id: @account.id)
      @error = "You are banned from this channel."
      return false
    end

    if channel_limit_reached?(@account)
      @error = LIMIT_MESSAGE
      return false
    end

    @membership = @channel.memberships.new(
      account: @account,
      display_name: @display_name.presence || default_display_name,
      role: :member,
      status: :active,
      joined_at: Time.current
    )

    if @membership.save
      true
    else
      @error = @membership.errors.full_messages.to_sentence
      false
    end
  end

  private

  def default_display_name
    @account.account_name.presence || @account.email.split("@").first
  end
end
