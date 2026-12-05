module Kiln
  module Content
    class Entry
      # SLUG.md or SLUG.html, or SLUG.LOCALE.md for a translation. A locale is two lowercase letters,
      # optionally followed by a dash and two uppercase letters: es, ja, pt-BR.
      FILENAME = /\A(?<name>.+?)(?:\.(?<locale>[a-z]{2}(?:-[A-Z]{2})?))?\.(?<format>md|html)\z/
      # A leading YYYY-MM-DD or YYYY-MM date. The slug is the rest of the name, or the whole name when
      # it is only a date. A month-only date means the 1st of that month.
      DATED = /\A(?<date>\d{4}-\d{2}(?:-\d{2})?)(?:-(?<slug>.+))?\z/

      # format is "md" or "html". An HTML body is used as written.
      attr_reader :collection, :path, :slug, :locale, :format, :attributes, :body, :published_at

      # siblings is the Collection the entry belongs to, which resolves its wikilinks.
      def initialize(collection, path, siblings: nil)
        @collection, @path, @siblings = collection&.to_s, Pathname(path), siblings
        match = FILENAME.match(@path.basename.to_s) or raise ArgumentError, "#{@path} is not a content file: its name must end in .md or .html"
        @locale, @format = match[:locale], match[:format]
        dated = DATED.match(match[:name])
        @slug = (dated && dated[:slug]) || match[:name]
        text = @path.read
        @attributes, @body = Frontmatter.parse(text)
        @frontmatter_lines = text.delete_suffix(body).count("\n")
        @published_at = attributes["published_at"] || (filename_date(dated[:date]) if dated)
        @translations = {}
      end

      # The visible translation from SLUG.LOCALE.md, or nil.
      def translation(locale)
        entry = @translations[locale.to_s]
        entry if entry && (Content.show_drafts || entry.published?)
      end

      def add_translation(entry) = @translations[entry.locale] = entry

      def title = attributes["title"] || slug.titleize
      def draft? = attributes["draft"] == true
      def scheduled? = published_at.present? && published_at.in_time_zone.future?
      def published? = !draft? && !scheduled?

      def markdown? = format == "md"

      def html
        if markdown? && Content.source_positions
          html = Markdown.render(body, path:, line_offset: @frontmatter_lines).html_safe
          return wikilink_url ? Wikilinks.resolve(self, html, @siblings, wikilink_url).html : html
        end
        wikilink_url ? linked.html : rendered
      end

      # The h2 and h3 headings, each with level, id and text. Every one has an id: Markdown headings
      # get one from commonmarker, and an HTML heading without one gets it from its text.
      def headings = @headings ||= Headings.list(wikilink_url ? linked.html : rendered)

      # The id of every element in html, for checking links to its anchors.
      def ids = @ids ||= rendered.scan(Headings::ID).map { CGI.unescapeHTML(it.compact.first) }.to_set

      # Slugs of the visible entries this entry links to, by wikilink or by an href equal to an
      # entry's URL, without its own slug. Needs Kiln::Content.wikilinks for the collection.
      def links = linked.links

      # Wikilinks to slugs with no visible entry ("slug"), and links to an entry's anchor that it
      # has no element for ("slug#anchor").
      def missing_links = linked.missing

      def to_param = slug
      def [](key) = attributes[key.to_s]
      def to_h = attributes

      def respond_to_missing?(name, include_private = false) = attributes.key?(name.to_s) || super

      def method_missing(name, *args)
        attributes.key?(name.to_s) && args.empty? ? attributes[name.to_s] : super
      end

      private
        def rendered
          @rendered ||= (markdown? ? Markdown.render(body) : Headings.anchor(body)).html_safe
        end

        def wikilink_url = @siblings && Content.wikilink_url(collection)

        def linked
          @linked ||= begin
            url = wikilink_url or raise Kiln::Error, "#{path} has no wikilinks. Turn them on with Kiln::Content.wikilinks(:#{collection || "name"}) { ... }"
            Wikilinks.resolve(self, rendered, @siblings, url)
          end
        end

        def filename_date(date)
          Date.iso8601(date.length == 7 ? "#{date}-01" : date)
        rescue Date::Error
          raise ArgumentError, "#{path} starts with an invalid date: #{date}"
        end
    end
  end
end
