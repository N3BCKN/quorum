# Redis connection pool backing technical presence (live-connection tracking).
#
# App servers are stateless (CLAUDE.md), so presence state lives in shared Redis,
# never per-process memory. Keys go on the SAME logical DB as Action Cable (/1,
# config/cable.yml) — NOT Sidekiq's (/0) or rate-limit's (/2) — per the realtime
# skill, so presence never collides with job queues. Lazy-connecting: nothing
# dials Redis at boot, only on the first presence read/write.
Rails.application.config.x.presence_redis = ConnectionPool.new(size: 5, timeout: 1) do
  Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1"))
end
