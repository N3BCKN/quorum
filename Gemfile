source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.3"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# PostgreSQL database
gem 'pg', '~> 1.5', '>= 1.5.9'
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"
# Use Redis adapter to run Action Cable in production
gem "redis", ">= 4.0.1"

gem "action_policy"
gem 'omniauth-google-oauth2'
gem 'omniauth-linkedin-oauth2'
# CSRF protection for the OmniAuth request phase (POST /auth/:provider) — required by OmniAuth 2.x
gem 'omniauth-rails_csrf_protection'

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Opt-in two-factor authentication for password login: TOTP (RFC 6238) generation
# and verification (rotp) + QR provisioning codes for authenticator apps (rqrcode).
gem "rotp", "~> 6.3"
gem "rqrcode", "~> 3.2"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 1.2"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # Test framework
  gem "rspec-rails"

  # Generates the OpenAPI document from passing request specs (the doc can't drift
  # from behaviour). Provides the `path/response/run_test!` DSL and `rake rswag:specs:swaggerize`.
  gem "rswag-specs"

  # Realistic fake data for the large-volume seed generator (db/seeds/large.rb)
  gem "ffaker"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Opens sent mail in the browser instead of delivering it [https://github.com/ryanb/letter_opener]
  gem "letter_opener"
end

gem "sidekiq", "~> 8.1"

gem "view_component", "~> 4.12"

# OpenAPI: serve the generated spec (rswag-api) and the browsable Swagger UI
# (rswag-ui) at /api-docs. The spec itself is GENERATED from request specs by
# rswag-specs (dev/test) — see spec/swagger_helper.rb and spec/requests/api/v1/*_doc_spec.rb.
gem "rswag-api"
gem "rswag-ui"

# Message formatting: server-side Markdown rendering (Redcarpet) with syntax
# highlighting for fenced code blocks (Rouge). Output is sanitized via the
# built-in Rails sanitize() allowlist — see app/services/message_formatter.rb.
gem "redcarpet", "~> 3.6"
gem "rouge", "~> 4.5"
