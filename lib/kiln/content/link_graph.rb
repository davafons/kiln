module Kiln
  module Content
    # An interactive view of Collection#graph: a box of HTML links over an <svg> of edges, drawn by
    # a small inline script and styled by an inline stylesheet that apps theme with CSS custom
    # properties. No dependencies.
    module LinkGraph
      SCRIPT = File.read(File.join(__dir__, "link_graph.js")).freeze
      STYLE = File.read(File.join(__dir__, "link_graph.css")).freeze

      # The nodes and edges a graph draws: Collection#graph (or a Hash with its shape), cut to the
      # entries within depth links of current and to the limit closest, best-linked nodes. degree
      # counts links in the whole graph. Nodes keep the graph's order.
      def self.data(graph, current: nil, depth: nil, limit: nil, label: nil, kind: nil)
        graph = graph.deep_symbolize_keys
        nodes, edges = graph.fetch(:nodes), graph.fetch(:edges).map { [ it[:from].to_s, it[:to].to_s ] }
        neighbours = Hash.new { |hash, key| hash[key] = Set.new }
        edges.each { |from, to| neighbours[from] << to; neighbours[to] << from }

        distance = { current => 0 }
        if current && depth
          frontier = [ current ]
          1.upto(depth) do |step|
            frontier = frontier.flat_map { neighbours[it].to_a }.reject { distance.key?(it) }.uniq
            frontier.each { distance[it] = step }
          end
          nodes = nodes.select { distance.key?(it[:slug].to_s) }
        end
        if limit && nodes.size > limit
          ranked = nodes.each_with_index.sort_by { |node, i| [ node[:slug].to_s == current ? 0 : 1, distance.fetch(node[:slug].to_s, depth.to_i + 1), -neighbours[node[:slug].to_s].size, i ] }
          kept = ranked.first(limit).map(&:last).to_set
          nodes = nodes.select.with_index { |_, i| kept.include?(i) }
        end

        ids = nodes.to_set { it[:slug].to_s }
        {
          nodes: nodes.map do |node|
            slug = node[:slug].to_s
            { id: slug, title: node[:title], label: (node[label] if label), kind: (node[kind] if kind), url: node[:url], degree: neighbours[slug].size }.compact
          end,
          edges: edges.select { |pair| pair.all? { ids.include?(it) } }.map { |from, to| { from:, to: } }
        }
      end

      module Helper
        # kiln_link_graph(Kiln::Content.collection(:wiki), current: @page, depth: 1, label: :short)
        #
        # source is a collection with wikilinks or the Hash from Collection#graph. label and kind
        # name the node attributes for the label and for data-kind. depth: nil draws the whole
        # graph. still: true settles the layout before painting, as prefers-reduced-motion does.
        # The script and stylesheet are written once per page, with the request's CSP nonce
        # unless nonce: is false or a nonce of the app's own. Other options are attributes of the box.
        def kiln_link_graph(source, current: nil, depth: nil, limit: nil, label: nil, kind: :kind, still: false, nonce: true, **options)
          current = current.respond_to?(:slug) ? current.slug : current&.to_s
          graph = source.respond_to?(:graph) ? source.graph(*[ label, kind ].compact) : source
          data = LinkGraph.data(graph, current:, depth:, limit:, label:, kind:)
          box = tag.div(
            **options.except(:class, :aria, :data),
            class: [ "kiln-graph", options[:class] ],
            role: "group",
            aria: { label: "Link graph" }.merge(options[:aria] || {}),
            data: { kiln_graph: data, current:, still: (true if still) }.merge(options[:data] || {})
          )
          return box if @kiln_link_graph_assets

          @kiln_link_graph_assets = true
          nonce = content_security_policy_nonce if nonce == true
          safe_join([ tag.style(LinkGraph::STYLE.html_safe, nonce: nonce || nil), box, javascript_tag(LinkGraph::SCRIPT, nonce: nonce || nil) ], "\n")
        end
      end
    end
  end
end
