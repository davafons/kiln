require "pathname"
require_relative "version"

module Kiln
  class Generator
    class Error < StandardError; end

    def initialize(path, url: nil, force: false)
      @root = Pathname(path).expand_path
      @url = url
      @force = force
    end

    def call
      files = build_files
      check_conflicts!(files.keys) unless @force

      files.each do |relative, content|
        target = @root.join(relative)
        target.dirname.mkpath
        target.write(content)
        File.chmod(0o755, target) if relative == "bin/rails"
      end

      files.keys
    end

    private
      def check_conflicts!(paths)
        existing = paths.select { @root.join(it).exist? || @root.join(it).symlink? }
        return if existing.empty?

        raise Error, "#{@root} already has #{existing.first(3).join(", ")}. Pass --force to overwrite."
      end

      def build_files
        {
          ".gitignore" => "/dist/\n/log/\n/tmp/\n",
          "Gemfile" => gemfile,
          "Rakefile" => <<~RUBY_FILE,
            require_relative "config/application"
            Rails.application.load_tasks
          RUBY_FILE
          "config.ru" => <<~RUBY_FILE,
            require_relative "config/environment"
            run Rails.application
          RUBY_FILE
          "bin/rails" => <<~RUBY_FILE,
            #!/usr/bin/env ruby
            APP_PATH = File.expand_path("../config/application", __dir__)
            require "bundler/setup"
            require "rails/commands"
          RUBY_FILE
          "config/application.rb" => <<~RUBY_FILE,
            require "bundler/setup"
            require "rails"
            require "action_controller/railtie"
            require "action_view/railtie"

            Bundler.require(*Rails.groups)
            require "kiln/content"

            module DocsSite
              class Application < Rails::Application
                config.load_defaults 8.1
                config.enable_reloading = Rails.env.development?
                config.eager_load = Rails.env.production?
                config.consider_all_requests_local = Rails.env.development?
              end
            end
          RUBY_FILE
          "config/environment.rb" => <<~RUBY_FILE,
            require_relative "application"
            Rails.application.initialize!
          RUBY_FILE
          "config/routes.rb" => <<~RUBY_FILE,
            Rails.application.routes.draw do
              get "/(:slug)", to: "docs#show", as: :doc, format: false
            end
          RUBY_FILE
          "config/kiln.rb" => kiln_config,
          "app/controllers/docs_controller.rb" => <<~RUBY_FILE,
            class DocsController < ActionController::Base
              def show
                @docs = Kiln::Content.collection(:docs)
                @doc = @docs.find(params[:slug] || "index")
              end
            end
          RUBY_FILE
          "app/views/docs/show.html.erb" => <<~ERB,
            <!doctype html>
            <html lang="en">
              <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <title><%= @doc.title %></title>
              </head>
              <body>
                <nav aria-label="Documentation">
                  <ul>
                    <% @docs.each do |entry| %>
                      <li><%= link_to entry.title, doc_path(entry.slug == "index" ? nil : entry.slug),
                        aria: { current: ("page" if entry == @doc) } %></li>
                    <% end %>
                  </ul>
                </nav>
                <main><%= @doc.html %></main>
              </body>
            </html>
          ERB
          "content/docs/index.md" => "---\ntitle: Documentation\n---\n\n# Documentation\n"
        }
      end

      def gemfile
        requirement = "~> #{Kiln::VERSION.split(".").first(2).join(".")}"
        <<~GEMFILE
          source "https://rubygems.org"

          gem "kiln", #{requirement.inspect}
          gem "commonmarker", "~> 2.9", require: false
          gem "puma", group: :development
        GEMFILE
      end

      def kiln_config
        config = @url ? "Kiln.configure { |config| config.url = #{@url.inspect} }\n\n" : ""
        config + <<~RUBY_FILE
          Kiln::Content.order(:docs, by: [ :order, :title ])

          Kiln.pages do
            params :doc, slug: -> { Kiln::Content.collection(:docs).map { it.slug == "index" ? nil : it.slug } }
          end
        RUBY_FILE
      end
  end
end
