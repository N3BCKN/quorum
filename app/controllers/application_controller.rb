class ApplicationController < ActionController::Base
  include Authentication
  include ActionPolicy::Controller

  # The Action Policy authorization subject is the signed-in Account.
  authorize :account, through: :current_account

  # Fail closed: every action must authorize (via authorize!) unless it explicitly
  # opts out with skip_verify_authorized. Scope-only actions (index) opt out of the
  # authorize! check and instead enforce authorized_scope via verify_authorized_scoped.
  verify_authorized

  rescue_from ActionPolicy::Unauthorized do
    redirect_back fallback_location: root_path, alert: "You are not authorized to do that."
  end

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes
end
