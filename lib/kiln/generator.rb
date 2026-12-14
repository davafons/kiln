require "fileutils"
require "pathname"
require_relative "version"

module Kiln
  # Generates the smallest Rails 8.1 app that boots, reloads in development, builds with
  # `kiln:build` and tests with `Kiln::TestHelper`.
  class Generator
    class Error < StandardError; end

    attr_reader :root, :name

    def initialize(path, docs: false, markdown: false, tailwind: false, hotwire: false, url: nil, force: false)
      @root = Pathname(path).expand_path
      @name = @root.basename.to_s
      @docs = docs
      @markdown = markdown || docs
      @tailwind = tailwind
      @hotwire = hotwire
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
      def assets?
        @tailwind || @hotwire
      end

      def module_name
        parts = @name.scan(/[A-Za-z0-9]+/).map { it[0].upcase + it[1..] }
        candidate = parts.join
        candidate = "Site" if candidate.empty?
        candidate = "Site#{candidate}" if candidate.match?(/\A\d/)
        candidate
      end

      def site_title
        words = @name.scan(/[A-Za-z0-9]+/)
        words.empty? ? "Site" : words.map(&:capitalize).join(" ")
      end

      def kiln_requirement
        "~> #{Kiln::VERSION.split(".").first(2).join(".")}"
      end

      def check_conflicts!(paths)
        existing = paths.select { @root.join(it).exist? }
        return if existing.empty?

        raise Error, "#{@root} already has #{existing.first(3).join(", ")}. Pass --force to overwrite."
      end

      def build_files
        files = {
          ".gitignore" => gitignore,
          "Gemfile" => gemfile,
          "Rakefile" => rakefile,
          "config.ru" => config_ru,
          "bin/rails" => bin_rails,
          "config/application.rb" => application_rb,
          "config/environment.rb" => environment_rb,
          "config/routes.rb" => routes_rb,
          "config/kiln.rb" => kiln_rb,
          "app/views/layouts/application.html.erb" => layout_erb,
          "test/site_test.rb" => site_test_rb
        }

        if @docs
          files.merge!(
            "app/controllers/docs_controller.rb" => docs_controller_rb,
            "app/views/docs/show.html.erb" => "<%= @doc.html.html_safe %>\n",
            "app/views/docs/not_found.html.erb" => not_found_erb,
            "content/docs/index.md" => docs_index_md,
            "content/docs/getting-started.md" => docs_getting_started_md
          )
          files["public/docs.css"] = docs_css unless @tailwind
        else
          files.merge!(
            "app/controllers/pages_controller.rb" => pages_controller_rb,
            "app/views/pages/not_found.html.erb" => not_found_erb
          )
          if @markdown
            files["app/views/pages/home.html.md"] = home_md
          else
            files["app/views/pages/home.html.erb"] = home_erb
          end
        end

        if @tailwind
          files["app/assets/tailwind/application.css"] = tailwind_css
          files["app/assets/builds/.keep"] = ""
        end

        if @hotwire
          files.merge!(
            "config/importmap.rb" => importmap_rb,
            "app/javascript/application.js" => application_js,
            "app/javascript/controllers/application.js" => controllers_application_js,
            "app/javascript/controllers/index.js" => controllers_index_js
          )
        end

        files
      end

      def gitignore
        lines = %w[/dist /log/* /tmp/*]
        lines += %w[/app/assets/builds/* !/app/assets/builds/.keep] if @tailwind
        "#{lines.join("\n")}\n"
      end

      def gemfile
        lines = [
          'source "https://rubygems.org"',
          "",
          'gem "railties", "~> 8.1"',
          'gem "actionpack", "~> 8.1"',
          %(gem "kiln", "#{kiln_requirement}"),
          'gem "puma"'
        ]
        lines << 'gem "commonmarker", "~> 2.9"' if @markdown
        lines << 'gem "propshaft"' if assets?
        lines << 'gem "tailwindcss-rails", "~> 4.4"' if @tailwind
        if @hotwire
          lines << 'gem "importmap-rails"'
          lines << 'gem "turbo-rails"'
          lines << 'gem "stimulus-rails"'
        end
        "#{lines.join("\n")}\n"
      end

      def rakefile
        <<~RUBY
          require_relative "config/application"
          Rails.application.load_tasks
        RUBY
      end

      def config_ru
        <<~RUBY
          require_relative "config/environment"
          run Rails.application
          Rails.application.load_server
        RUBY
      end

      def bin_rails
        <<~RUBY
          #!/usr/bin/env ruby
          APP_PATH = File.expand_path("../config/application", __dir__)
          require "bundler/setup"
          require "rails/commands"
        RUBY
      end

      def environment_rb
        <<~RUBY
          require_relative "application"
          Rails.application.initialize!
        RUBY
      end

      def application_rb
        content_require = @markdown ? "\nrequire \"kiln/content\"\n" : ""
        <<~RUBY
          require "bundler/setup"
          require "rails"
          require "action_controller/railtie"
          require "action_view/railtie"

          Bundler.require(*Rails.groups)#{content_require}
          module #{module_name}
            class Application < Rails::Application
              config.load_defaults Rails::VERSION::STRING.to_f
              config.enable_reloading = Rails.env.development?
              config.eager_load = Rails.env.production?
              config.consider_all_requests_local = !Rails.env.production?
              config.log_level = :warn if Rails.env.production?
            end
          end
        RUBY
      end

      def routes_rb
        if @docs
          <<~RUBY
            Rails.application.routes.draw do
              get "/404", to: "docs#not_found"
              get "/(:slug)", to: "docs#show", as: :doc, format: false
            end
          RUBY
        else
          <<~RUBY
            Rails.application.routes.draw do
              root "pages#home"
              get "/404", to: "pages#not_found"
            end
          RUBY
        end
      end

      def kiln_rb
        url_line = @url ? %(  config.url = #{@url.inspect}) : '  # config.url = "https://example.com"'
        lines = [
          "Kiln.configure do |config|",
          url_line,
          '  config.not_found = "/404"',
          "end"
        ]

        if @docs
          lines << ""
          lines << "Kiln::Content.order(:docs, by: [ :order, :title ])"
          lines << ""
          lines << "Kiln.pages do"
          lines << '  params :doc, slug: -> { Kiln::Content.collection("docs").map { it.slug == "index" ? nil : it.slug } }'
          lines << "end"
        end

        "#{lines.join("\n")}\n"
      end

      def pages_controller_rb
        <<~RUBY
          class PagesController < ActionController::Base
            layout "application"

            def home
            end

            def not_found
              render status: :not_found
            end
          end
        RUBY
      end

      def docs_controller_rb
        <<~RUBY
          class DocsController < ActionController::Base
            layout "application"
            helper_method :docs, :doc_url_path

            def show
              @doc = docs.find(params[:slug] || "index")
              @previous = docs.previous(@doc)
              @next = docs.next(@doc)
            end

            def not_found
              render status: :not_found
            end

            private
              def docs
                @docs ||= Kiln::Content.collection("docs")
              end

              def doc_url_path(entry)
                entry.slug == "index" ? "/" : "/\#{entry.slug}"
              end
          end
        RUBY
      end

      def layout_erb
        head_tags = []
        if @tailwind
          tag = @hotwire ? '<%= stylesheet_link_tag "tailwind", data: { turbo_track: "reload" } %>' : '<%= stylesheet_link_tag "tailwind" %>'
          head_tags << "    #{tag}"
        elsif @docs
          head_tags << '    <link rel="stylesheet" href="/docs.css">'
        end
        head_tags << "    <%= javascript_importmap_tags %>" if @hotwire
        head_block = head_tags.empty? ? "" : "#{head_tags.join("\n")}\n"

        if @docs
          docs_layout_erb(head_block)
        else
          <<~ERB
            <!DOCTYPE html>
            <html lang="en">
              <head>
                <meta charset="utf-8">
                <meta name="viewport" content="width=device-width, initial-scale=1">
                <title>#{site_title}</title>
            #{head_block}  </head>
              <body>
                <main>
                  <%= yield %>
                </main>
              </body>
            </html>
          ERB
        end
      end

      def docs_layout_erb(head_block)
        <<~ERB
          <!DOCTYPE html>
          <html lang="en">
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1">
              <title><%= [ @doc&.title || "Not found", "#{site_title}" ].join(" · ") %></title>
              <% if @doc&.[](:description) %><meta name="description" content="<%= @doc[:description] %>"><% end %>
          #{head_block}  </head>
            <body>
              <header class="docs-header">
                <a href="/"><%= "#{site_title}" %></a>
              </header>
              <div class="docs-shell">
                <aside class="docs-nav">
                  <nav aria-label="Documentation">
                    <% docs.group_by { it[:group] }.each do |group, entries| %>
                      <% if group %><p class="docs-group"><%= group %></p><% end %>
                      <ul>
                        <% entries.each do |entry| %>
                          <li><a href="<%= doc_url_path(entry) %>"<%= ' aria-current="page"'.html_safe if entry == @doc %>><%= entry.title %></a></li>
                        <% end %>
                      </ul>
                    <% end %>
                  </nav>
                </aside>
                <main class="docs-main">
                  <article class="docs-prose">
                    <%= yield %>
                  </article>
                  <% if @previous || @next %>
                    <nav class="docs-pager" aria-label="Pages">
                      <% if @previous %><a href="<%= doc_url_path(@previous) %>">&larr; <%= @previous.title %></a><% else %><span></span><% end %>
                      <% if @next %><a href="<%= doc_url_path(@next) %>"><%= @next.title %> &rarr;</a><% end %>
                    </nav>
                  <% end %>
                </main>
                <% if @doc && @doc.headings.any? %>
                  <aside class="docs-toc">
                    <nav aria-label="On this page">
                      <p class="docs-group">On this page</p>
                      <ul>
                        <% @doc.headings.each do |heading| %>
                          <li class="toc-h<%= heading.level %>"><a href="#<%= heading.id %>"><%= heading.text %></a></li>
                        <% end %>
                      </ul>
                    </nav>
                  </aside>
                <% end %>
              </div>
            </body>
          </html>
        ERB
      end

      def home_erb
        <<~ERB
          <h1>#{site_title}</h1>
          <p>Built with Kiln.</p>
        ERB
      end

      def home_md
        <<~MARKDOWN
          # #{site_title}

          Built with Kiln.
        MARKDOWN
      end

      def not_found_erb
        <<~ERB
          <h1>Page not found</h1>
          <p><a href="/">Back to home</a></p>
        ERB
      end

      def docs_index_md
        <<~MARKDOWN
          ---
          title: Introduction
          group: Start
          order: 1
          description: Overview of #{site_title}.
          ---

          # #{site_title}

          Write documentation as Markdown files in `content/docs/`.

          ## Next steps

          Read [Getting started](/getting-started) to add pages and build the site.
        MARKDOWN
      end

      def docs_getting_started_md
        <<~MARKDOWN
          ---
          title: Getting started
          group: Start
          order: 2
          description: Add pages and build #{site_title}.
          ---

          # Getting started

          Each `.md` file in `content/docs/` becomes a page. Frontmatter sets `title`, `group`, `order` and `description`.

          ## Preview locally

          ```sh
          bin/rails server
          ```

          ## Build static files

          ```sh
          RAILS_ENV=production bin/rails kiln:build
          bin/rails kiln:serve
          ```
        MARKDOWN
      end

      def docs_css
        <<~CSS
          :root {
            color-scheme: light dark;
            --bg: #ffffff;
            --fg: #18181b;
            --muted: #64748b;
            --border: #e4e4e7;
            --surface: #f4f4f5;
            --accent: #0f172a;
          }
          @media (prefers-color-scheme: dark) {
            :root {
              --bg: #111113;
              --fg: #f4f4f5;
              --muted: #a1a1aa;
              --border: #27272a;
              --surface: #18181b;
              --accent: #ffffff;
            }
          }
          * { box-sizing: border-box; }
          body { margin: 0; font: 16px/1.65 system-ui, -apple-system, sans-serif; background: var(--bg); color: var(--fg); }
          a { color: inherit; }
          .docs-header { border-bottom: 1px solid var(--border); padding: 0.9rem 1.5rem; font-weight: 600; }
          .docs-header a { text-decoration: none; }
          .docs-shell { display: grid; grid-template-columns: 14rem minmax(0, 44rem) 13rem; gap: 2.5rem; max-width: 78rem; margin: 0 auto; padding: 2rem 1.5rem; }
          .docs-group { margin: 1.25rem 0 0.4rem; font-size: 0.75rem; font-weight: 600; text-transform: uppercase; letter-spacing: 0.05em; color: var(--muted); }
          .docs-nav ul, .docs-toc ul { list-style: none; margin: 0; padding: 0; }
          .docs-nav li, .docs-toc li { margin: 0.2rem 0; }
          .docs-nav a, .docs-toc a { display: block; padding: 0.2rem 0; font-size: 0.92rem; text-decoration: none; color: var(--muted); }
          .docs-nav a[aria-current="page"], .docs-nav a:hover, .docs-toc a:hover { color: var(--accent); font-weight: 500; }
          .docs-toc .toc-h3 { padding-left: 0.75rem; }
          .docs-prose h1 { margin-top: 0; line-height: 1.2; }
          .docs-prose h2 { margin-top: 2rem; line-height: 1.3; }
          .docs-prose code { font: 0.88em/1.5 ui-monospace, SFMono-Regular, monospace; background: var(--surface); padding: 0.12rem 0.35rem; border-radius: 4px; }
          .docs-prose pre { background: var(--surface); border: 1px solid var(--border); border-radius: 6px; padding: 0.9rem 1rem; overflow-x: auto; }
          .docs-prose pre code { background: none; padding: 0; }
          .docs-pager { display: flex; justify-content: space-between; gap: 1rem; margin-top: 3rem; padding-top: 1.25rem; border-top: 1px solid var(--border); font-size: 0.92rem; }
          @media (max-width: 64rem) { .docs-shell { grid-template-columns: 14rem minmax(0, 1fr); } .docs-toc { display: none; } }
          @media (max-width: 44rem) { .docs-shell { grid-template-columns: 1fr; } }
        CSS
      end

      def tailwind_css
        if @docs
          "@import \"tailwindcss\";\n\n#{docs_css}"
        else
          "@import \"tailwindcss\";\n"
        end
      end

      def importmap_rb
        <<~RUBY
          pin "application"
          pin "@hotwired/turbo-rails", to: "turbo.min.js"
          pin "@hotwired/stimulus", to: "stimulus.min.js"
          pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
          pin_all_from "app/javascript/controllers", under: "controllers"
        RUBY
      end

      def application_js
        <<~JS
          import "@hotwired/turbo-rails"
          import "controllers"
        JS
      end

      def controllers_application_js
        <<~JS
          import { Application } from "@hotwired/stimulus"

          const application = Application.start()
          export { application }
        JS
      end

      def controllers_index_js
        <<~JS
          import { application } from "controllers/application"
          import { eagerLoadControllersFrom } from "@hotwired/stimulus-loading"

          eagerLoadControllersFrom("controllers", application)
        JS
      end

      def site_test_rb
        if @docs
          <<~RUBY
            ENV["RAILS_ENV"] ||= "test"
            require_relative "../config/environment"
            require "rails/test_help"
            require "kiln/test_helper"

            class SiteTest < ActiveSupport::TestCase
              include Kiln::TestHelper

              test "the docs build repeatably" do
                kiln_build(repeatable: true) do |output|
                  assert output.join("index.html").file?
                  assert output.join("getting-started.html").file?
                  assert output.join("404.html").file?
                end
              end

              test "the home page renders navigation and content" do
                assert_page "/", selector: "h1", text: "#{site_title}"
                assert_page "/getting-started", selector: "nav[aria-label='On this page'] a[href='#preview-locally']"
              end

              test "the 404 page responds with 404" do
                assert_page "/404", status: 404, selector: "h1", text: "Page not found"
              end
            end
          RUBY
        else
          <<~RUBY
            ENV["RAILS_ENV"] ||= "test"
            require_relative "../config/environment"
            require "rails/test_help"
            require "kiln/test_helper"

            class SiteTest < ActiveSupport::TestCase
              include Kiln::TestHelper

              test "the site builds repeatably" do
                kiln_build(repeatable: true) do |output|
                  assert output.join("index.html").file?
                  assert output.join("404.html").file?
                end
              end

              test "the home page renders" do
                assert_page "/", selector: "h1", text: "#{site_title}"
              end

              test "the 404 page responds with 404" do
                assert_page "/404", status: 404, selector: "h1", text: "Page not found"
              end
            end
          RUBY
        end
      end
  end
end
