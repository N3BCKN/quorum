# Cache store backing controller `rate_limit` declarations.
#
# App servers are stateless (CLAUDE.md), so rate-limit counters must live in
# shared Redis, never per-process memory. Uses a logical DB distinct from
# Action Cable (/1) and Sidekiq (/0). Lazy-connecting: nothing dials Redis at
# boot, only on the first rate-limited request.
Rails.application.config.x.rate_limit_store = ActiveSupport::Cache::RedisCacheStore.new(
  url: ENV.fetch("RATE_LIMIT_REDIS_URL", "redis://localhost:6379/2"),
  namespace: "quorum:rl",
  # Never let a Redis hiccup take down a request — fail open and log.
  error_handler: ->(method:, returning:, exception:) {
    Rails.logger.error("[rate_limit] #{method} failed: #{exception.class}: #{exception.message}")
  }
)
