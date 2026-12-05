module Kiln
  module Content
    # [[slug]], [[slug#anchor]], [[slug|text]] and [[#anchor]] in an entry's HTML, for a collection
    # turned on with Kiln::Content.wikilinks. The HTML is edited as a string: only the text of each
    # wikilink changes.
    module Wikilinks
      Result = Data.define(:html, :links, :missing)

      WIKILINK = /\[\[(?<slug>[^\[\]|#]*)(?:#(?<anchor>[^\[\]|]+))?(?:\|(?<text>[^\[\]]+))?\]\]/
      # Text inside these elements is never a wikilink.
      SKIP = %w[a code pre svg math kbd samp].to_set.freeze
      ATTRIBUTES = %q{(?:"[^"]*"|'[^']*'|[^'">])*}
      # A comment, a raw text element with its content, a tag, or text.
      TOKEN = %r{<!--.*?-->|<(?:script|style|textarea|template)\b#{ATTRIBUTES}>.*?</(?:script|style|textarea|template)\s*>|<(?<close>/?)(?<tag>[a-zA-Z][\w:-]*)(?<attributes>#{ATTRIBUTES})>|[^<]+|<}mi
      HREF = /<a\s(?:#{ATTRIBUTES}\s)?href\s*=\s*(?:"(?<href>[^"]*)"|'(?<href>[^']*)')/i

      # Resolves the wikilinks in an entry's html against the visible entries of its collection.
      # links are the slugs of the entries it links to, by wikilink or by an href equal to an
      # entry's URL. missing are wikilinks to unknown slugs ("slug") and links to an anchor the
      # target has no element for ("slug#anchor").
      def self.resolve(entry, html, collection, url)
        entries, by_url = collection.link_targets(url)
        links, missing = [], []
        depth = 0
        html = String.new(html).gsub(TOKEN) do
          token = Regexp.last_match
          if token[:tag]
            depth = [ depth + (token[:close].empty? ? 1 : -1), 0 ].max if SKIP.include?(token[:tag].downcase) && !token[:attributes].end_with?("/")
            token[0]
          elsif depth.zero? && !token[0].start_with?("<") && token[0].include?("[[")
            token[0].gsub(WIKILINK) { link(Regexp.last_match, entry, entries, url, missing) }
          else
            token[0]
          end
        end

        html.scan(HREF) do
          path, anchor = CGI.unescapeHTML(Regexp.last_match[:href]).split("#", 2)
          target = by_url[path] or next
          target = entry if target.slug == entry.slug
          links << target.slug
          missing << "#{target.slug}##{anchor}" if anchor && !target.ids.include?(anchor)
        end

        Result.new(html: html.html_safe, links: (links.uniq - [ entry.slug ]), missing: missing.uniq)
      end

      def self.link(match, entry, entries, url, missing)
        slug = CGI.unescapeHTML(match[:slug]).strip
        anchor = match[:anchor] && CGI.unescapeHTML(match[:anchor]).strip
        return match[0] if slug.empty? && anchor.nil?

        target = slug.empty? ? entry : entries[slug]
        slug = target.slug if target
        text = match[:text]&.strip || ERB::Util.html_escape(target&.title || slug)
        href = ERB::Util.html_escape([ url.call(slug), anchor ].compact.join("#"))
        if target
          %(<a href="#{href}" class="wikilink">#{text}</a>)
        else
          missing << slug
          %(<a href="#{href}" class="wikilink missing">#{text}</a>)
        end
      end
    end
  end
end
