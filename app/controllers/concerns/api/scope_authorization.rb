module Api
  # Token scopes narrow what a token may do ON TOP OF the policies — never a replacement
  # for them. Reads need "read", writes need "write", and "write" implies "read" (a token
  # that can change a thing can read it). A default token (scopes: ["read"]) is read-only.
  module ScopeAuthorization
    extend ActiveSupport::Concern

    private

    # Insufficient scope is an honest 403: the caller is already authenticated, so there
    # is nothing to enumerate (unlike a hidden resource, which 404s).
    def require_scope
      required = write_request? ? "write" : "read"
      return if @api_token.scopes.include?(required)
      return if required == "read" && @api_token.scopes.include?("write")

      render_api_error(
        code: "forbidden",
        status: :forbidden,
        message: %(This token is missing the required "#{required}" scope.)
      )
    end
  end
end
