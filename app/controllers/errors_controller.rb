# Rails-level error pages, reached via `config.exceptions_app = routes`:
#   - not_found            → unmatched routes / bare 404s (generic context)
#   - internal_server_error → 500; MUST be self-sufficient (no DB/session/shell),
#                             since app state may be broken when it renders
#   - unprocessable_entity → 422
class ErrorsController < ApplicationController
  # Error pages must render without forcing a login, and without assuming any
  # authorization ran.
  allow_unauthenticated_access
  skip_verify_authorized
  # The error routes answer every verb (via: :all), including non-GET requests
  # that would otherwise trip CSRF before reaching the action.
  skip_forgery_protection

  # Generic 404 still wants the shell when the visitor is signed in — resume the
  # session softly (no redirect) so we can choose shell vs plain. The 500/422
  # actions deliberately do NOT touch the session or the database.
  before_action :resume_session, only: :not_found

  def not_found
    render_resource_not_found(context: :generic)
  end

  def internal_server_error
    render "errors/internal_server_error", layout: "error", status: :internal_server_error
  end

  def unprocessable_entity
    render "errors/unprocessable_entity", layout: "error", status: :unprocessable_entity
  end
end
