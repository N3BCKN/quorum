# Shared 100-channel-per-account cap for every path that creates a Membership
# (join public, create channel, accept invitation). The server is the source of
# truth: each join path calls #channel_limit_reached? and surfaces LIMIT_MESSAGE
# as a clean error — never a 500, never a silent fail.
#
# This is a SOFT product limit, not a security invariant: a plain count is fine.
# The only concurrency that matters (double-joining the SAME channel) is already
# blocked by the unique (account_id, channel_id) index. A benign cross-channel
# race could let an account reach 101 under simultaneous joins — self-correcting,
# since the next join is blocked.
module EnforcesChannelLimit
  MAX_CHANNELS = 100
  LIMIT_MESSAGE = "You've reached the maximum of 100 channels. Leave a channel to join another."

  private

  def channel_limit_reached?(account)
    account.memberships.status_active.count >= MAX_CHANNELS
  end
end
