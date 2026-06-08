# Redis connection pool backing unread counters (per-account room/conversation
# badges). Same logical DB as Action Cable (/1) and presence — these are
# realtime-class keys, never on Sidekiq's DB (/0). A dedicated pool (not the
# presence pool) so unread traffic and presence heartbeats can't starve each
# other. Lazy-connecting: nothing dials Redis at boot.
Rails.application.config.x.unread_redis = ConnectionPool.new(size: 5, timeout: 1) do
  Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1"))
end
