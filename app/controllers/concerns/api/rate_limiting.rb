module Api
  # Per-token (and per-IP for unauthenticated attempts) rate limiting, backed by the
  # SHARED Redis store used by the rest of the app (config/initializers/rate_limiting.rb)
  # — never per-process memory, because app servers are stateless. Fixed wall-clock
  # windows keyed by the minute slot, so X-RateLimit-Reset is exact without depending on
  # store TTL semantics.
  #
  # Known limitation (acceptable for the skeleton): a fixed window permits up to a 2x
  # burst across the minute boundary. Sliding-window / GCRA is the future upgrade.
  module RateLimiting
    extend ActiveSupport::Concern

    WINDOW          = 60   # seconds
    READ_LIMIT      = 300  # GET/HEAD per token / minute
    WRITE_LIMIT     = 60   # mutations per token / minute
    UNAUTH_IP_LIMIT = 60   # failed/unauthenticated attempts per IP / minute

    private

    # Per-token budget, applied AFTER authentication. Reads are generous; writes are ~5x
    # stricter (they cost DB writes and broadcasts). Emits X-RateLimit-* on every
    # authenticated response; a 429 also carries Retry-After. Fails open if the store is
    # unreachable (the store's error_handler returns nil), advertising the full budget.
    def throttle_authenticated_token!
      limit = write_request? ? WRITE_LIMIT : READ_LIMIT
      count = increment("api:tok:#{@api_token.id}:#{write_request? ? 'w' : 'r'}:#{window_slot}")

      if count.nil?
        set_rate_limit_headers(limit: limit, remaining: limit)
        return
      end

      set_rate_limit_headers(limit: limit, remaining: [ limit - count, 0 ].max)
      return if count <= limit

      render_api_error(
        code: "rate_limited",
        status: :too_many_requests,
        message: "Rate limit exceeded. Slow down and retry.",
        headers: { "Retry-After" => retry_after_seconds }
      )
    end

    # Per-IP gate for UNAUTHENTICATED attempts only (token brute-force). Counts only
    # failed auths, so it never throttles a legitimately authenticated client's per-token
    # budget. Silent on the happy path (it is not the caller's real budget); surfaces only
    # as a 429 when tripped. Returns true if it rendered, so the auth layer halts.
    def throttle_unauthenticated_ip!
      count = increment("api:ip:#{request.remote_ip}:#{window_slot}")
      return false if count.nil? || count <= UNAUTH_IP_LIMIT

      render_api_error(
        code: "rate_limited",
        status: :too_many_requests,
        message: "Too many requests. Retry later.",
        headers: { "Retry-After" => retry_after_seconds }
      )
      true
    end

    def increment(key)
      rate_limit_store.increment(key, 1, expires_in: WINDOW.seconds)
    end

    def set_rate_limit_headers(limit:, remaining:)
      response.set_header("X-RateLimit-Limit", limit.to_s)
      response.set_header("X-RateLimit-Remaining", remaining.to_s)
      response.set_header("X-RateLimit-Reset", reset_epoch.to_s)
    end

    def window_slot
      Time.current.to_i / WINDOW
    end

    def reset_epoch
      (window_slot + 1) * WINDOW
    end

    def retry_after_seconds
      [ reset_epoch - Time.current.to_i, 1 ].max
    end

    def write_request?
      !request.get? && !request.head?
    end

    def rate_limit_store
      Rails.application.config.x.rate_limit_store
    end
  end
end
