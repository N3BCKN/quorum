# Sidekiq runs on its own logical Redis DB (/0) so it stays isolated from
# Action Cable, which uses REDIS_URL with a /1 fallback (config/cable.yml).
# Override SIDEKIQ_REDIS_URL in deployment to point at the shared Redis.
redis_url = ENV.fetch("SIDEKIQ_REDIS_URL", "redis://localhost:6379/0")

Sidekiq.configure_server do |config|
  config.redis = { url: redis_url }
end

Sidekiq.configure_client do |config|
  config.redis = { url: redis_url }
end
