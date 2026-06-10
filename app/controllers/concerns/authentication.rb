module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?, :current_account, :email_confirmation_required?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  def authenticated?
    resume_session
  end

  def current_account
    Current.account
  end

  # Confirmed-email gate (SOFT policy). NOT a global before_action — applied
  # explicitly on the handful of "email-trust" write actions (creating a channel,
  # sending invitations). To switch to a HARD policy, add a global
  # `before_action :require_confirmed_email` in ApplicationController after
  # require_authentication.
  def require_confirmed_email
    return if Current.account.nil? || Current.account.email_confirmed?

    redirect_to email_confirmation_pending_path, alert: "Please confirm your email to continue."
  end

  # For the layout banner: true only when signed in AND not yet confirmed.
  def email_confirmation_required?
    Current.account.present? && !Current.account.email_confirmed?
  end

  def require_authentication
    resume_session || request_authentication
  end

  def resume_session
    Current.session ||= find_session_by_cookie
  end

  def find_session_by_cookie
    Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
  end

  def request_authentication
    session[:return_to_after_authenticating] = request.url
    redirect_to new_session_path
  end

  def after_authentication_url
    session.delete(:return_to_after_authenticating) || root_url
  end

  def start_new_session_for(account)
    # Rotate the Rails session on privilege change to prevent session fixation,
    # preserving the post-auth return target captured before login.
    return_to = session[:return_to_after_authenticating]
    reset_session
    session[:return_to_after_authenticating] = return_to if return_to

    account.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |record|
      Current.session = record
      cookies.signed.permanent[:session_id] = {
        value: record.id,
        httponly: true,
        same_site: :lax,
        secure: Rails.env.production?
      }
    end
  end

  def terminate_session
    Current.session&.destroy
    cookies.delete(:session_id, same_site: :lax, secure: Rails.env.production?)
  end
end
