module Api
  # Bearer-only authentication for the API. Resolves the token from the Authorization
  # header and sets the current account to its OWNER, so the existing Action Policy stack
  # authorizes API requests with zero duplication — never a cookie session.
  module Authentication
    extend ActiveSupport::Concern

    included do
      # Refresh last_used_at after a successful request. after_action does not run when a
      # before_action halts, so this only fires once the request actually went through.
      after_action :touch_token_last_used
    end

    private

    # Sets @api_token / @current_account, or renders a NEUTRAL 401. Missing, malformed,
    # unknown, revoked and expired are deliberately indistinguishable: the API must not
    # be usable as an oracle for which tokens exist or why one failed.
    def authenticate_api_token!
      token = resolve_api_token

      if token&.active?
        @api_token = token
        @current_account = token.account
        tag_request_log
      else
        reject_unauthenticated
      end
    end

    # Look the token up by its PUBLIC prefix, then confirm with a timing-safe comparison
    # of the full SHA-256 digests. We never query by the secret-derived digest. The
    # prefix is non-unique, so every candidate is compared; both digests are 64-char hex
    # (equal length) so secure_compare never short-circuits on a length mismatch.
    def resolve_api_token
      header = request.authorization
      return unless header&.start_with?("Bearer ")

      raw = header.split(" ", 2).last.to_s.strip
      return if raw.blank? || !raw.start_with?(ApiToken::PREFIX)

      digest = ApiToken.digest_for(raw)
      ApiToken.where(token_prefix: raw[0, ApiToken::PREFIX_LENGTH]).includes(:account).find do |candidate|
        ActiveSupport::SecurityUtils.secure_compare(candidate.token_digest, digest)
      end
    end

    # An unauthenticated request is first run through the per-IP brute-force gate (so a
    # token-guessing flood is throttled even though it never authenticates), then
    # rejected with the neutral 401.
    def reject_unauthenticated
      return if throttle_unauthenticated_ip!

      render_api_error(code: "unauthorized", status: :unauthorized, message: "Invalid or missing API token.")
    end

    # Lazy, coarse "last seen": write at most ~once a minute per token so a hot token
    # does not write its row on every request. update_column skips validations, callbacks
    # and updated_at — this is an auth side-effect, not a user edit. A failure here must
    # never turn a successful response into a 500.
    def touch_token_last_used
      return unless @api_token
      return if @api_token.last_used_at && @api_token.last_used_at > 1.minute.ago

      @api_token.update_column(:last_used_at, Time.current)
    rescue StandardError => e
      # Must never 500 a successful response, but a SUSTAINED failure (e.g. DB outage)
      # should surface to the error reporter, not vanish into a log line.
      Rails.error.report(e, handled: true, source: "api", context: { token_prefix: @api_token&.token_prefix })
    end

    # Trace a request by its id and the token PREFIX only — never the raw token or its
    # digest, so a credential can never land in the logs.
    def tag_request_log
      Rails.logger.info("[api] request_id=#{request.request_id} token_prefix=#{@api_token.token_prefix}")
    end
  end
end
