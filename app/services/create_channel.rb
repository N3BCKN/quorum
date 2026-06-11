# Creates a Channel and makes the creator its owner + admin Membership.
# Multi-model, multi-step => service object (per CLAUDE.md).
#
# The owner's Membership#display_name defaults from the creator's identity but is
# a per-channel value, distinct from Account#account_name (the hard naming rule).
class CreateChannel
  include EnforcesChannelLimit

  attr_reader :channel, :error

  def initialize(account:, attributes:)
    @account = account
    @attributes = attributes
  end

  def call
    @channel = Channel.new(@attributes)

    if channel_limit_reached?(@account)
      @error = LIMIT_MESSAGE
      return false
    end

    @channel.owner = @account

    Channel.transaction do
      @channel.save!
      @channel.memberships.create!(
        account: @account,
        display_name: default_display_name,
        role: :admin,
        status: :active,
        joined_at: Time.current
      )
    end
    true
  rescue ActiveRecord::RecordInvalid
    @error = @channel.errors.full_messages.to_sentence
    false
  end

  private

  def default_display_name
    @account.account_name.presence || @account.email.split("@").first
  end
end
