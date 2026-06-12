module Api
  module V1
    # Bearer-only JSON API base. Inherits ActionController::API (NOT ApplicationController)
    # so it carries none of the HTML stack — no cookie session, no flash, no layouts, and
    # no protect_from_forgery: there is no cookie to protect, the Bearer token is the only
    # credential, so CSRF cannot exist. Every API controller inherits from here; all shared
    # plumbing lives in the included concerns and subclasses only define actions.
    class BaseController < ActionController::API
      include ActionPolicy::Controller
      include Api::ErrorResponses
      include Api::Authentication
      include Api::RateLimiting
      include Api::ScopeAuthorization
      include Api::CursorPagination

      # Reuse the EXISTING policies unchanged: they authorize against :account, which we
      # source from the token owner via #current_account below — no session involved.
      authorize :account, through: :current_account
      verify_authorized

      before_action :authenticate_api_token!     # 401 (neutral) on failure
      before_action :throttle_authenticated_token! # 429 + headers, per token
      before_action :require_scope               # 403 on insufficient scope

      # JSON 404 envelope for any unmatched /api/v1/* path (instead of the HTML 404).
      # Reached only after the before_action chain passes; it authorizes no resource, so
      # it opts out of the verify_authorized check.
      skip_verify_authorized only: :not_found

      def not_found
        render_api_error(code: "not_found", status: :not_found, message: "Resource not found.")
      end

      private

      # The authenticated principal for Action Policy — the Bearer token's owner, set in
      # #authenticate_api_token!. NEVER a cookie session.
      def current_account
        @current_account
      end
    end
  end
end
