# OmniAuth providers for slice 1 authentication.
#
# Credentials are read from Rails encrypted credentials with an ENV fallback.
# Expected credentials shape (edit via `bin/rails credentials:edit`):
#
#   google_oauth2:
#     client_id: "..."
#     client_secret: "..."
#   linkedin:
#     client_id: "..."
#     client_secret: "..."
#
# ENV fallback: GOOGLE_CLIENT_ID / GOOGLE_CLIENT_SECRET,
#               LINKEDIN_CLIENT_ID / LINKEDIN_CLIENT_SECRET.
#
# CSRF protection for the request phase is provided by the
# omniauth-rails_csrf_protection gem (POST /auth/:provider only).

google = Rails.application.credentials.google_oauth2 || {}
linkedin = Rails.application.credentials.linkedin || {}

Rails.application.config.middleware.use OmniAuth::Builder do
  provider :google_oauth2,
           google[:client_id] || ENV["GOOGLE_CLIENT_ID"],
           google[:client_secret] || ENV["GOOGLE_CLIENT_SECRET"],
           scope: "email,profile"

  provider :linkedin,
           linkedin[:client_id] || ENV["LINKEDIN_CLIENT_ID"],
           linkedin[:client_secret] || ENV["LINKEDIN_CLIENT_SECRET"]
end

OmniAuth.config.logger = Rails.logger
OmniAuth.config.on_failure = proc { |env| Sessions::OmniauthsController.action(:failure).call(env) }
