require "bundler/setup"
require "rails"
require "action_controller/railtie"
require "action_view/railtie"

Bundler.require(*Rails.groups)

require "kiln/content"

# Hotwire Spark injects markup into every page, so only the development server loads it. A build in
# development would fail with it active.
if Rails.env.development? && defined?(Rails::Server)
  require "action_cable/engine"
  require "hotwire-spark"
end

module Docs
  class Application < Rails::Application
    config.load_defaults Rails::VERSION::STRING.to_f
    config.enable_reloading = Rails.env.development?
    config.eager_load = Rails.env.production?
    config.consider_all_requests_local = !Rails.env.production?
    config.action_controller.perform_caching = Rails.env.production?
    config.log_level = :warn if Rails.env.production?
    config.active_support.deprecation = Rails.env.test? ? :stderr : :log unless Rails.env.production?

    if defined?(Hotwire::Spark)
      config.action_cable.cable = { "adapter" => "async" }
      config.hotwire.spark.html_extensions += %w[md]
    end
  end
end
