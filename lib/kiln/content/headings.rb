module Kiln
  module Content
    # The h2 and h3 elements of an entry's HTML. Ids are added with string edits, so every other
    # byte of the HTML stays as written.
    module Headings
      Heading = Data.define(:level, :id, :text)

      PATTERN = %r{<h([23])(\s[^>]*)?>(.*?)</h\1\s*>}mi
      ID = /\sid\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>"']+))/i

      # Gives every h2 and h3 without an id one made from its text, as commonmarker's header_ids
      # do for Markdown: lowercased, without punctuation, spaces as dashes, and -1, -2 appended
      # when the id is already used anywhere in the HTML.
      def self.anchor(html)
        used = html.scan(ID).map { it.compact.first }.to_set
        html.gsub(PATTERN) do
          heading, attributes, inner = $&, $2.to_s, $3
          next heading if attributes.match?(ID)

          id = unique(slug(text(inner)).presence || "section", used)
          heading.sub(/\A<h[23]/i) { %(#{it} id="#{ERB::Util.html_escape(id)}") }
        end
      end

      def self.list(html)
        html.scan(PATTERN).map do |level, attributes, inner|
          id = ID.match(attributes.to_s)&.captures&.compact&.first
          Heading.new(level: level.to_i, id: id && CGI.unescapeHTML(id), text: text(inner))
        end
      end

      def self.text(inner) = CGI.unescapeHTML(inner.gsub(/<[^>]*>/, "")).squish

      def self.slug(text) = text.downcase.gsub(/[^\p{L}\p{M}\p{N}\p{Pc} -]/, "").tr(" ", "-")

      def self.unique(id, used)
        candidate, n = id, 0
        candidate = "#{id}-#{n += 1}" while used.include?(candidate)
        used << candidate
        candidate
      end
    end
  end
end
