module Kiln
  # Declarations from config/kiln.rb: param sources and skips, keyed by route name, and the path
  # prefixes that limit the build.
  class Pages
    attr_reader :sources, :skips, :scopes

    def initialize
      @sources = {}
      @skips = {}
      @scopes = []
    end

    # scope "/wiki"
    #
    # Builds only the routes under these prefixes. A route is under "/wiki" when the start of its
    # path, before the first param or optional segment, is "/wiki" or starts with "/wiki/".
    def scope(*prefixes)
      prefixes.each do |prefix|
        raise ArgumentError, "scope #{prefix.inspect} must be a path that starts with /" unless prefix.is_a?(String) && prefix.start_with?("/")

        @scopes << (prefix == "/" ? prefix : prefix.chomp("/"))
      end
    end

    # True for a route path such as "/wiki/:slug(.:format)" under one of the scopes, or for any
    # path when there are none.
    def in_scope?(route_path)
      return true if scopes.empty?

      literal = route_path[/\A[^:*(]*/]
      scopes.any? { it == "/" || literal == it || literal.start_with?("#{it}/") }
    end

    # params :post, -> { Post.all.map { { slug: it.slug } } }
    # params :health, locale: [ nil, "es", "ja" ]
    # params :archive, -> { Archive.all.map { { year: it.year } } }, locale: [ nil, "es" ]
    #
    # Value lists build every combination of their values. A nil value leaves the key out, for
    # optional segments such as "(:locale)". A list may be a lambda, called at build time. With both a
    # source and value lists, every hash from the source is combined with every combination.
    def params(route_name, source = nil, **values)
      raise ArgumentError, "params :#{route_name} needs a callable source" unless source.nil? || source.respond_to?(:call)
      raise ArgumentError, "params :#{route_name} needs a source or value lists" if source.nil? && values.empty?

      @sources[route_name.to_sym] =
        if values.empty? then source
        elsif source.nil? then -> { combinations(values) }
        else -> { source.call.to_a.product(combinations(values)).map { |params, extra| params.merge(extra) } }
        end
    end

    def skip(route_name, reason: nil)
      @skips[route_name.to_sym] = reason
    end

    def declared_names = (sources.keys + skips.keys).uniq

    private
      def combinations(values)
        lists = values.map { |key, list| (list.respond_to?(:call) ? list.call : list).to_a.map { { key => it } } }
        lists.first.product(*lists.drop(1)).map { it.reduce(:merge).compact }
      end
  end
end
