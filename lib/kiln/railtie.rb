require "rails/railtie"

# Apps gate development-only routes and gems on KILN_BUILD. When the command runs a kiln task it is
# set as Kiln loads, so config/application.rb sees it after Bundler.require. The tasks also set it
# for a task that invokes them.
ENV["KILN_BUILD"] = "1" if defined?(Rake.application) && Rake.application.top_level_tasks.any? { it.start_with?("kiln:") }

module Kiln
  class Railtie < ::Rails::Railtie
    # config/kiln.rb holds Kiln.configure and Kiln.pages. Param sources are lambdas, so loading it
    # early (before the app's models exist) is fine.
    initializer "kiln.load_config", before: :load_config_initializers do |app|
      file = app.root.join("config/kiln.rb")
      load file if file.exist?
    end

    # Requests carry the configured host. Allow it when the app restricts hosts.
    initializer "kiln.hosts", after: "kiln.load_config" do |app|
      hosts = app.config.hosts
      hosts << Kiln.config.host if hosts.any? && !hosts.include?(Kiln.config.host)
    end

    rake_tasks do
      Dir[File.expand_path("../tasks/kiln/*.rake", __dir__)].sort.each { load it }
    end
  end
end
