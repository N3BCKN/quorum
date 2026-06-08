# Unread counters: fast per-(account, scope) badge state in Redis. The DURABLE
# truth is the DB read cursor (RoomRead#last_read_message_id for rooms,
# ConversationParticipant#last_read_message_id for DMs); Redis is the hot cache so
# the send path and badge reads never run COUNT(*) (scalability skill).
#
# One hash per (account, scope): fields `count`, `mentions`, `seen` (= highest
# message id already counted). `seen` makes the bump IDEMPOTENT — a job retry, or
# a message already counted, is a no-op (id <= seen). Mentions are tracked
# separately so the nav can show an @-indicator distinct from general unread.
#
# Keys carry NO TTL: they are explicitly reset on read, not expired (unlike
# presence). On memory-pressure eviction a key is rebuilt from the DB cursor on
# the next render (see #read_or_backfill); the only transient cost is mentions,
# which have no DB persistence and reset to 0 on eviction (accepted tradeoff —
# mention counting is Redis-only by design, no Mention model in this slice).
#
# scope strings: "room#{id}" or "conv#{id}". Account-scoped key:
#   unread:a#{account_id}:#{scope}
module Unread
  MAX_DISPLAY = 99 # nav caps at "99+"; the stored count is exact.

  # Count a new message at one recipient. No-op when message_id <= seen (already
  # counted / retry). Returns [count, mentions] after the bump.
  BUMP = <<~LUA.freeze
    local seen = tonumber(redis.call('HGET', KEYS[1], 'seen')) or 0
    if tonumber(ARGV[1]) <= seen then
      return { tonumber(redis.call('HGET', KEYS[1], 'count')) or 0,
               tonumber(redis.call('HGET', KEYS[1], 'mentions')) or 0 }
    end
    local count = redis.call('HINCRBY', KEYS[1], 'count', 1)
    local mentions = tonumber(redis.call('HGET', KEYS[1], 'mentions')) or 0
    if ARGV[2] == '1' then mentions = redis.call('HINCRBY', KEYS[1], 'mentions', 1) end
    redis.call('HSET', KEYS[1], 'seen', ARGV[1])
    return { count, mentions }
  LUA

  module_function

  def key(account_id, scope) = "unread:a#{account_id}:#{scope}"

  def room_scope(room_id) = "room#{room_id}"
  def conv_scope(conversation_id) = "conv#{conversation_id}"

  # Idempotent increment for one recipient. `seen_id` is the message id; pass
  # mentioned: true to also bump the mention counter. Returns { count:, mentions: }.
  def bump(account_id, scope, seen_id, mentioned:)
    count, mentions = with do |redis|
      redis.eval(BUMP, keys: [ key(account_id, scope) ], argv: [ seen_id.to_i, mentioned ? "1" : "0" ])
    end
    { count: count.to_i, mentions: mentions.to_i }
  rescue Redis::BaseConnectionError => e
    degraded("bump", e)
    { count: 0, mentions: 0 }
  end

  # Mark a scope read up to `latest_id`: zero both counters and advance `seen` so
  # already-delivered messages can never be re-counted. Idempotent.
  def reset(account_id, scope, latest_id)
    with do |redis|
      redis.hset(key(account_id, scope), "count", 0, "mentions", 0, "seen", latest_id.to_i)
    end
    { count: 0, mentions: 0 }
  rescue Redis::BaseConnectionError => e
    degraded("reset", e)
    { count: 0, mentions: 0 }
  end

  # Seed a cold key from a DB-derived count (backfill). Sets count + seen; leaves
  # mentions at 0 (no DB source). Only used when a key is missing.
  def seed(account_id, scope, count:, seen:)
    with do |redis|
      redis.hset(key(account_id, scope), "count", count.to_i, "mentions", 0, "seen", seen.to_i)
    end
  rescue Redis::BaseConnectionError => e
    degraded("seed", e)
    nil
  end

  # Batched read for badge rendering — one pipelined round-trip, never N calls.
  # Returns { scope => { count:, mentions:, present: } }. `present: false` means the
  # key is cold (caller may backfill). Degrades to all-absent on Redis failure.
  def read(account_id, scopes)
    scopes = scopes.uniq
    return {} if scopes.empty?

    rows = with do |redis|
      redis.pipelined { |p| scopes.each { |s| p.hmget(key(account_id, s), "count", "mentions") } }
    end
    scopes.zip(rows).each_with_object({}) do |(scope, (count, mentions)), acc|
      acc[scope] = if count.nil?
        { count: 0, mentions: 0, present: false }
      else
        { count: count.to_i, mentions: mentions.to_i, present: true }
      end
    end
  rescue Redis::BaseConnectionError => e
    degraded("read", e)
    scopes.index_with { { count: 0, mentions: 0, present: false } }
  end

  # Sum a list of { count:, mentions: } into one aggregate (channel rail / DM icon).
  def total(badges)
    badges.each_with_object({ count: 0, mentions: 0 }) do |b, acc|
      acc[:count] += b[:count].to_i
      acc[:mentions] += b[:mentions].to_i
    end
  end

  def with(&block)
    Rails.application.config.x.unread_redis.with(&block)
  end

  def degraded(op, error)
    Rails.logger.warn("Unread.#{op} degraded: #{error.class}: #{error.message}")
  end
end
