module Api
  # The ONE error contract for the whole API. Every error path — the auth layer's 401,
  # the rate limiter's 429, scope's 403, and each rescued exception below — renders
  # through {#render_api_error}, so the envelope {"error":{"code","message"}} is byte-for-
  # byte identical everywhere, including responses raised outside an action.
  module ErrorResponses
    extend ActiveSupport::Concern

    included do
      # Rails matches the LAST-registered handler first, so the StandardError catch-all
      # is declared FIRST and the specific rescues AFTER it — otherwise it would swallow
      # them and every error would become a 500.
      rescue_from StandardError,                       with: :handle_internal_error
      rescue_from ActiveRecord::RecordNotFound,        with: :handle_not_found
      rescue_from ActionPolicy::Unauthorized,          with: :handle_policy_denied
      rescue_from ActiveRecord::RecordInvalid,         with: :handle_validation_error
      rescue_from ActionController::ParameterMissing,  with: :handle_parameter_missing
    end

    private

    # The single envelope renderer. `code` is a stable machine token, `message` is human
    # text; `details` is only attached for validation errors. Extra headers (e.g.
    # Retry-After on a 429) ride along so even non-action error paths set them.
    def render_api_error(code:, status:, message:, headers: {}, details: nil)
      headers.each { |name, value| response.set_header(name, value.to_s) }

      body = { code: code, message: message }
      body[:details] = details if details.present?

      render json: { error: body }, status: status
    end

    def handle_not_found(_error)
      render_api_error(code: "not_found", status: :not_found, message: "Resource not found.")
    end

    # Anti-enumeration: a resource the token may not see must be indistinguishable from
    # one that does not exist, so a denied READ collapses to the same neutral 404. A
    # denied MUTATION keeps an honest 403 — the caller already proved token possession,
    # so there is nothing to enumerate. This mirrors the web app's ContextualErrors rule.
    def handle_policy_denied(_error)
      if request.get? || request.head?
        render_api_error(code: "not_found", status: :not_found, message: "Resource not found.")
      else
        render_api_error(code: "forbidden", status: :forbidden, message: "You are not allowed to do that.")
      end
    end

    def handle_validation_error(error)
      render_api_error(
        code: "validation_failed",
        status: :unprocessable_entity,
        message: "Validation failed.",
        details: validation_details(error.record)
      )
    end

    # Machine-readable {field, code} pairs (the error TYPE symbol, e.g. "blank",
    # "too_long") — NEVER raw full_messages. full_messages interpolate attribute VALUES
    # and human wording (e.g. "Email has already been taken"), echoing user input and
    # acting as a resource/account enumeration oracle. Codes carry no values. (A future
    # write endpoint that takes an email should additionally avoid leaking a "taken"
    # code for it — handle that at the endpoint, generically, when it exists.)
    def validation_details(record)
      record.errors.map { |error| { field: error.attribute, code: error.type } }
    end

    def handle_parameter_missing(error)
      render_api_error(code: "bad_request", status: :bad_request, message: "Missing required parameter: #{error.param}.")
    end

    # Never leak a stack trace, class, or message to a client. In dev/test
    # (Rails.env.local?) re-raise so the real error surfaces in the console and specs; in
    # production report it and return a neutral 500 envelope.
    def handle_internal_error(error)
      raise error if Rails.env.local?

      # Tag with request id + token prefix so an auth/scope-layer regression that surfaces
      # as a generic 500 is still traceable and alertable (never the raw token).
      Rails.error.report(
        error,
        handled: true,
        source: "api",
        context: { request_id: request.request_id, token_prefix: @api_token&.token_prefix }
      )
      render_api_error(code: "internal_error", status: :internal_server_error, message: "Something went wrong.")
    end
  end
end
