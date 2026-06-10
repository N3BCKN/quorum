# Technical presence: who is actually connected right now. Lives ONLY in Redis
# (never PostgreSQL — DOMAIN.md/realtime skill), on the Action Cable logical DB.
#
# Source of truth is a per-account SET `presence:account:<id>` holding one member
# per live PresenceChannel subscription (a random connection id). A SET — not an
# integer counter — so SREM is idempotent and can never underflow into a phantom
# "online", and a tab whose key TTL-expired (e.g. background-throttled heartbeat)
# simply re-adds its own id on the next ping. TTL is refreshed on every touch;
# expiry = offline, the safety net for hard network loss that never fires
# `unsubscribed`.
#
# What others SEE is the EFFECTIVE status: the user-set status (enum on Account)
# overrides this technical signal (dnd/away show through a live connection;
# user-set offline hides presence entirely).
module Presence
  TTL = 30 # seconds; client pings every TTL/2 to refresh.
  MAX_LOOKUP = 500 # cap a single online_ids sweep so the pipeline can't be amplified.

  # Add this connection and refresh the TTL. Returns 1 only when the account goes
  # from no connections to one (empty -> non-empty), so callers broadcast "online"
  # exactly once — for the first tab AND for a tab that re-appears after its key
  # had expired. A steady heartbeat (id already present) returns 0: no firehose.
  TOUCH = <<~LUA.freeze
    local added = redis.call('SADD', KEYS[1], ARGV[1])
    redis.call('EXPIRE', KEYS[1], ARGV[2])
    if added == 1 and redis.call('SCARD', KEYS[1]) == 1 then return 1 else return 0 end
  LUA

  # Remove this connection. Returns 1 only on the transition to offline: this
  # connection was actually present AND it was the last one. A repeat call, or a
  # call after the key already TTL-expired, removes nothing and returns 0 — no
  # underflow, no spurious "offline" re-broadcast.
  DROP = <<~LUA.freeze
    local removed = redis.call('SREM', KEYS[1], ARGV[1])
    if removed == 1 and redis.call('SCARD', KEYS[1]) == 0 then
      redis.call('DEL', KEYS[1])
      return 1
    end
    return 0
  LUA

  module_function

  def key(account_id) = "presence:account:#{account_id}"

  # A live connection appeared or refreshed. `conn_id` is unique per subscription.
  # Returns true on the empty -> online transition.
  def touch(account_id, conn_id)
    with { |redis| redis.eval(TOUCH, keys: [ key(account_id) ], argv: [ conn_id, TTL ]) } == 1
  end

  # A connection closed. Returns true on the online -> offline transition.
  def disconnect(account_id, conn_id)
    with { |redis| redis.eval(DROP, keys: [ key(account_id) ], argv: [ conn_id ]) } == 1
  end

  def online?(account_id)
    with { |redis| redis.exists?(key(account_id)) }
  rescue Redis::BaseConnectionError => e
    Rails.logger.warn("Presence.online? degraded: #{e.class}: #{e.message}")
    false
  end

  # Confirmed-offline check for the gate that decides whether to email a recipient
  # who isn't connected. Fails CLOSED, the opposite of online? (which fails OPEN
  # because "render as offline" is the safe default for a member list): returns true
  # ONLY when Redis confirms there is no live connection. On a Redis error we don't
  # actually know, so we return false (not-confirmed-offline) and the caller skips
  # the email rather than risk notifying a user who is in fact connected.
  def offline?(account_id)
    !with { |redis| redis.exists?(key(account_id)) }
  rescue Redis::BaseConnectionError => e
    Rails.logger.warn("Presence.offline? degraded (treating as not-offline): #{e.class}: #{e.message}")
    false
  end

  # Batched presence for list rendering — one pipelined round-trip, never N
  # EXISTS calls (scalability rule). Capped so the pipeline size can't be
  # amplified by a caller passing an unbounded id list. Returns the Set of online
  # account ids.
  def online_ids(account_ids)
    ids = account_ids.uniq.first(MAX_LOOKUP)
    return Set.new if ids.empty?

    flags = with { |redis| redis.pipelined { |p| ids.each { |id| p.exists(key(id)) } } }
    return Set.new if flags.nil?

    ids.zip(flags).each_with_object(Set.new) { |(id, n), set| set << id if n.to_i.positive? }
  rescue Redis::BaseConnectionError => e
    Rails.logger.warn("Presence.online_ids degraded: #{e.class}: #{e.message}")
    Set.new
  end

  # The rule others see: user-set status wins over the technical signal.
  # Pure (no Redis) so it is trivially testable.
  # - dnd / away / offline  -> shown as-is (offline = invisible)
  # - online                -> technical: connected ? "online" : "offline"
  def effective_status(user_status:, online:)
    return user_status.to_s unless user_status.to_s == "online"

    online ? "online" : "offline"
  end

  def effective_status_for(account)
    effective_status(user_status: account.status, online: online?(account.id))
  end

  # Sort order for member rosters: online first, then away, dnd, offline last.
  STATUS_ORDER = %w[online away dnd offline].freeze

  # Numeric sort key for a member's EFFECTIVE status. Pair `online:` with a batched
  # `online_ids` Set so the caller never makes a per-row Redis call:
  #   memberships.sort_by { |m| [rank(user_status: m.account.status,
  #                                    online: online_ids.include?(m.account_id)),
  #                              m.display_name.downcase] }
  def rank(user_status:, online:)
    STATUS_ORDER.index(effective_status(user_status:, online:)) || STATUS_ORDER.size
  end

  def with(&block)
    Rails.application.config.x.presence_redis.with(&block)
  end
end
