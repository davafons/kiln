module Kiln
  module Content
    class Collection
      include Enumerable

      attr_reader :name

      def initialize(name, dir)
        @name, @dir = name.to_s, Pathname(dir)
        @stamp = stamp
        loaded = files.map { Entry.new(@name, it, siblings: self) }
        loaded.group_by { [ it.slug, it.locale ] }.each_value do |same|
          raise ArgumentError, "#{same.map(&:path).to_sentence} have the same slug #{same.first.slug.inspect}" if same.size > 1
        end
        translations, entries = loaded.partition(&:locale)
        @entries = entries.sort_by { [ it.published_at&.in_time_zone || Time.at(0), it.slug ] }.reverse
        translations.each { attach(it) }
      end

      # Visible entries, newest first.
      def all
        Content.show_drafts ? @entries : @entries.select(&:published?)
      end

      def each(&) = all.each(&)

      def find(slug) = find_by(slug:) || raise(NotFound, "no #{name} entry with slug #{slug.inspect}")

      def find_by(slug:) = all.find { it.slug == slug.to_s }

      # True when files were added, removed or changed since loading.
      def stale? = stamp != @stamp

      # Visible entries that link to an entry (or a slug), in the order of all.
      def backlinks(entry)
        slug = entry.respond_to?(:slug) ? entry.slug : entry.to_s
        select { it.links.include?(slug) }
      end

      # The link graph as plain data, for an app to render as JSON. Nodes are the visible entries,
      # with slug, title, url and the named attributes (frontmatter keys or Entry methods, nil when
      # absent). Edges join two entries when either links to the other, once per pair, with from
      # and to in slug order.
      #
      #   graph(:kind) # => { nodes: [ { slug:, title:, url:, kind: }, ... ], edges: [ { from:, to: }, ... ] }
      def graph(*attributes)
        url = Content.wikilink_url(name) or raise Kiln::Error, "the #{name} collection has no wikilinks. Turn them on with Kiln::Content.wikilinks(:#{name}) { ... }"
        nodes = map do |entry|
          extra = attributes.to_h { [ it.to_sym, (entry.public_send(it) if entry.respond_to?(it)) ] }
          { slug: entry.slug, title: entry.title, url: url.call(entry.slug), **extra }
        end
        edges = flat_map { |entry| entry.links.map { [ entry.slug, it ].sort } }.uniq
        { nodes:, edges: edges.map { |from, to| { from:, to: } } }
      end

      # Visible entries by slug and by URL, for Wikilinks.
      def link_targets(url)
        (@link_targets ||= {})[[ Content.show_drafts, url ]] ||= begin
          by_slug = all.index_by(&:slug)
          [ by_slug, by_slug.transform_keys { url.call(it) } ]
        end
      end

      private
        def files = Dir[@dir.join("*.{md,html}")].sort

        def attach(translation)
          entry = @entries.find { it.slug == translation.slug }
          raise ArgumentError, "#{translation.path} is a translation, but no entry has the slug #{translation.slug.inspect}" unless entry

          entry.add_translation(translation)
        end

        def stamp = files.map { [ it, File.mtime(it) ] }
    end
  end
end
