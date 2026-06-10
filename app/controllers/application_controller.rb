class ApplicationController < ActionController::Base
  include Authentication
  include ActionPolicy::Controller
  include ContextualErrors

  # The Action Policy authorization subject is the signed-in Account.
  authorize :account, through: :current_account

  # Fail closed: every action must authorize (via authorize!) unless it explicitly
  # opts out with skip_verify_authorized. Scope-only actions (index) opt out of the
  # authorize! check and instead enforce authorized_scope via verify_authorized_scoped.
  verify_authorized

  # Default deny: redirect back with an alert. Extracted to a named handler so
  # controllers that neutralise a *view* denial to a 404 (anti-enumeration) can
  # still fall back to this for their write/management actions.
  rescue_from ActionPolicy::Unauthorized, with: :deny_authorization

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  private

  def deny_authorization(_error = nil)
    redirect_back fallback_location: root_path, alert: "You are not authorized to do that."
  end
end
