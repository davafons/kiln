require "json"
require "nokogiri"

module Kiln
  # The URLs a page points at, as written in its HTML. The asset export and the verifier both read
  # pages through this.
  module Links
    ATTRIBUTES = %w[href src srcset].freeze
    ELEMENTS = "//*[@href or @src or @srcset]"

    # URLs in an element's href, src and srcset attributes.
    def self.in(element)
      ATTRIBUTES.flat_map do |name|
        value = element[name]
        next [] if value.nil?

        name == "srcset" ? value.split(",").filter_map { it.split.first } : [ value ]
      end
    end

    # Characters a browser percent-encodes when it reads a URL, which URI() rejects: anything
    # outside ASCII, controls, spaces and " < > ` { } | \ ^.
    UNSAFE = /[^\x21-\x7E]|["<>`{}|\\^]/

    # The URL with those characters percent-encoded as UTF-8, ready for URI(). "#for-食べる" becomes
    # "#for-%E9%A3%9F%E3%81%B9%E3%82%8B".
    def self.escape(url)
      url.gsub(UNSAFE) { it.unpack("C*").map { format("%%%02X", it) }.join }
    end

    # The paths on host that the HTML and CSS files in dir point at, resolved against the URL each
    # file is served at.
    def self.paths(dir, host:)
      dir = Pathname(dir)
      Dir.glob("**/*.{html,css}", base: dir).sort.each_with_object(Set.new) do |file, paths|
        text = dir.join(file).read
        urls =
          if file.end_with?(".css")
            text.scan(Assets::CSS_REFERENCE).map { |url, import| (url || import).strip }
          else
            Nokogiri::HTML5(text).xpath(ELEMENTS).flat_map { self.in(it) }
          end
        base = URI(escape("https://#{host}#{page_path(file)}"))
        urls.each do |url|
          uri = URI.join(base, escape(url.strip))
          paths << uri.path if uri.is_a?(URI::HTTP) && uri.host.to_s.casecmp?(host)
        rescue URI::Error
          next
        end
      end
    end

    # The URL a file is served at: index.html -> /, docs/index.html -> /docs/, now.html -> /now.
    def self.page_path(file)
      path = "/#{file}"
      return path.delete_suffix("index.html") if File.basename(file) == "index.html"

      path.delete_suffix(".html")
    end

    # Module URLs in an importmap's imports and scopes, or nil when the JSON is not an importmap.
    def self.importmap(json)
      map = JSON.parse(json)
      urls = map.fetch("imports", {}).values + map.fetch("scopes", {}).values.flat_map(&:values)
      urls if urls.all?(String)
    rescue JSON::ParserError, NoMethodError, TypeError
      nil
    end
  end
end
