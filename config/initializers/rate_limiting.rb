# Cache store backing controller `rate_limit` declarations.
#
# App servers are stateless (CLAUDE.md), so rate-limit counters must live in
# shared Redis, never per-process memory. Uses a logical DB distinct from
# Action Cable (/1) and Sidekiq (/0). Lazy-connecting: nothing dials Redis at
# boot, only on the first rate-limited request.
#
# `||=`: environment configs load BEFORE initializers, so an env that presets a
# store wins (test.rb uses an in-process MemoryStore for deterministic, Redis-free
# rate-limit specs). Dev/prod leave it unset → Redis here.
Rails.application.config.x.rate_limit_store ||= ActiveSupport::Cache::RedisCacheStore.new(
  url: ENV.fetch("RATE_LIMIT_REDIS_URL", "redis://localhost:6379/2"),
  namespace: "quorum:rl",
  # Never let a Redis hiccup take down a request — fail open. BUT failing open
  # silently disables ALL rate limiting (incl. login brute-force protection), so a
  # degraded limiter must be loud: log an ALERT and route to the error reporter
  # (Sentry/etc. once subscribed) — not just a log line buried in stdout.
  error_handler: ->(method:, returning:, exception:) {
    Rails.logger.error("[rate_limit] ALERT store #{method} failed — FAILING OPEN: #{exception.class}: #{exception.message}")
    Rails.error.report(exception, handled: true, source: "rate_limit")
  }
)
