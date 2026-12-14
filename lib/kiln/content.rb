# Kiln content layer: Markdown views (.html.md, .html.md.erb), collections of Markdown and HTML
# files with YAML frontmatter, and single files. Optional and independent of the exporter, so
# server-rendered Rails apps can use it too. Load it with `require "kiln/content"` after adding the
# commonmarker gem (and optionally rouge for syntax highlighting). The content page of the docs
# (docs/app/views/pages/content.html.md) describes every feature; comments here cover only what the
# code does not show.
begin
  require "commonmarker"
rescue LoadError => error
  raise LoadError, "kiln/content needs the commonmarker gem. " \
    "Add `gem \"commonmarker\"` to your Gemfile. (#{error.message})"
end

begin
  require "rouge"
rescue LoadError
  # Rouge is optional. Without it, fenced code blocks render as plain <pre><code>.
end

require "kiln"
require "action_dispatch"
require_relative "content/markdown"
require_relative "content/frontmatter"
require_relative "content/handlers"
require_relative "content/headings"
require_relative "content/wikilinks"
require_relative "content/entry"
require_relative "content/collection"
require_relative "content/link_graph"

module Kiln
  module Content
    class NotFound < Kiln::Error; end

    class << self
      attr_writer :root, :show_drafts, :source_positions

      def root
        Pathname(@root || Rails.root.join("content"))
      end

      def show_drafts
        return @show_drafts unless @show_drafts.nil?
        Rails.env.development? && !Kiln.building?
      end

      def source_positions
        return false if Kiln.building?
        @source_positions == true
      end

      def collection(name)
        dir = root.join(name.to_s)
        if Kiln.building?
          Kiln.build_cache.fetch("kiln/content/#{dir}") { Collection.new(name, dir) }
        else
          cached = collections[dir]
          cached.nil? || cached.stale? ? collections[dir] = Collection.new(name, dir) : cached
        end
      end

      # Turns on wikilinks for the collection with this name. The block returns an entry's URL from
      # its slug:
      #
      #   Kiln::Content.wikilinks(:wiki) { "/wiki/#{it}" }
      def wikilinks(name, &url)
        raise ArgumentError, "wikilinks :#{name} needs a block that returns an entry's URL from its slug" unless url

        wikilink_urls[name.to_s] = url
      end

      def wikilink_url(name) = wikilink_urls[name.to_s]

      # Orders the collection with this name by attributes (frontmatter keys or Entry methods),
      # instead of newest first. A nil value sorts after every other, and the slug breaks ties:
      #
      #   Kiln::Content.order(:wiki, by: [ :part, :title ])
      def order(name, by:)
        keys = Array(by).map(&:to_sym)
        raise ArgumentError, "order :#{name} needs at least one attribute in by:" if keys.empty?

        orders[name.to_s] = keys
      end

      def order_for(name) = orders[name.to_s]

      # One Markdown file anywhere, such as a README or CONTRIBUTING.md, as an entry with
      # frontmatter, html and source positions. Read again when the file changes, once per build.
      def file(path)
        path = Pathname(path).expand_path
        if Kiln.building?
          Kiln.build_cache.fetch("kiln/content/file/#{path}") { Entry.new(nil, path) }
        else
          mtime = path.mtime
          cached = files[path]
          cached && cached[0] == mtime ? cached[1] : (files[path] = [ mtime, Entry.new(nil, path) ])[1]
        end
      end

      def reset!
        @root = @show_drafts = @source_positions = nil
        @collections = {}
        @files = {}
        @wikilink_urls = {}
        @orders = {}
      end

      private
        def collections
          @collections ||= {}
        end

        def files
          @files ||= {}
        end

        def wikilink_urls
          @wikilink_urls ||= {}
        end

        def orders
          @orders ||= {}
        end
    end
  end
end

ActionDispatch::ExceptionWrapper.rescue_responses["Kiln::Content::NotFound"] = :not_found

ActiveSupport.on_load(:action_view) do
  ActionView::Template.register_template_handler :md, Kiln::Content::Handlers::Markdown
  ActionView::Template.register_template_handler :"md.erb", Kiln::Content::Handlers::MarkdownERB
  include Kiln::Content::LinkGraph::Helper
end
