require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_mailbox/engine"
require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Quorum
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Don't generate system test files.
    config.generators.system_tests = nil

    # Route ActionMailer's deliver_later jobs to the dedicated low-priority
    # "mailers" queue (scalability: separate queues by latency class so email
    # never starves realtime/default work). Under load_defaults 8.1 this would
    # otherwise be nil and emails would land on the default queue.
    config.action_mailer.deliver_later_queue_name = :mailers

    # Authorization subject is the Account (wired in ApplicationController via
    # `authorize :account, through: :current_account`), so don't install
    # Action Policy's default `:user`/`current_user` controller context.
    config.action_policy.controller_authorize_current_user = false
    # Same for Action Cable channels (RoomChannel authorizes via :account); without
    # this, the default `:user => current_user` context crashes `subscribed`.
    config.action_policy.channel_authorize_current_user = false

    # Route 404/422/500 through the app (ErrorsController) instead of the static
    # public/*.html pages, so error pages match the design system. The static
    # pages remain as a last-resort fallback if ErrorsController itself fails.
    config.exceptions_app = routes
  end
end
