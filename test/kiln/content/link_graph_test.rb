require "test_helper"
require "kiln/content"

class Kiln::Content::LinkGraphTest < Kiln::TestCase
  # a - b - c - d, and a - e: a has three links, b two.
  GRAPH = {
    nodes: %w[a b c d e].map { { slug: it, title: it.upcase, url: "/wiki/#{it}", short: "#{it}!", kind: (it == "a" ? "article" : nil) } },
    edges: [ { from: "a", to: "b" }, { from: "b", to: "c" }, { from: "c", to: "d" }, { from: "a", to: "e" } ]
  }.freeze

  test "the whole graph keeps its order, with the degree of each node and the attributes asked for" do
    data = Kiln::Content::LinkGraph.data(GRAPH, label: :short, kind: :kind)

    assert_equal({ id: "a", title: "A", label: "a!", kind: "article", url: "/wiki/a", degree: 2 }, data[:nodes].first)
    assert_equal({ id: "b", title: "B", label: "b!", url: "/wiki/b", degree: 2 }, data[:nodes].second)
    assert_equal %w[a b c d e], data[:nodes].pluck(:id)
    assert_equal GRAPH[:edges], data[:edges]
  end

  test "depth keeps the entries within that many links of current, and the edges between them" do
    one = Kiln::Content::LinkGraph.data(GRAPH, current: "b", depth: 1)
    two = Kiln::Content::LinkGraph.data(GRAPH, current: "b", depth: 2)

    assert_equal %w[a b c], one[:nodes].pluck(:id)
    assert_equal [ { from: "a", to: "b" }, { from: "b", to: "c" } ], one[:edges]
    assert_equal %w[a b c d e], two[:nodes].pluck(:id)
    assert_equal [ 2, 2, 2 ], one[:nodes].pluck(:degree), "degree counts links in the whole graph"
  end

  test "limit keeps current, then the closest and best-linked nodes" do
    hub = { nodes: %w[hub x y z].map { { slug: it, title: it, url: "/#{it}" } },
            edges: [ { from: "hub", to: "x" }, { from: "hub", to: "y" }, { from: "hub", to: "z" }, { from: "y", to: "z" } ] }

    assert_equal %w[hub y], Kiln::Content::LinkGraph.data(hub, current: "hub", depth: 1, limit: 2)[:nodes].pluck(:id)
    assert_equal %w[hub x], Kiln::Content::LinkGraph.data(hub, current: "x", limit: 2)[:nodes].pluck(:id)
    assert_equal [ { from: "hub", to: "y" } ], Kiln::Content::LinkGraph.data(hub, current: "hub", depth: 1, limit: 2)[:edges]
  end

  test "a graph with string keys, as from JSON, works the same" do
    assert_equal Kiln::Content::LinkGraph.data(GRAPH, current: "b", depth: 1),
      Kiln::Content::LinkGraph.data(JSON.parse(GRAPH.to_json), current: "b", depth: 1)
  end

  test "kiln_link_graph renders a box with its data, and the script and stylesheet once per page" do
    html = render_graphs(<<~ERB)
      <%= kiln_link_graph graph, current: "b", depth: 1, label: :short, class: "mini", aria: { label: "Nearby" } %>
      <%= kiln_link_graph graph, still: true, id: "map" %>
    ERB
    first, second = Nokogiri::HTML5.fragment(html).css(".kiln-graph")

    assert_equal "kiln-graph mini", first["class"]
    assert_equal "div", first.name
    assert_equal [ "group", "Nearby", "b" ], [ first["role"], first["aria-label"], first["data-current"] ]
    assert_equal Kiln::Content::LinkGraph.data(GRAPH, current: "b", depth: 1, label: :short, kind: :kind).deep_stringify_keys, JSON.parse(first["data-kiln-graph"])
    assert_equal [ "map", "Link graph", "true", nil ], [ second["id"], second["aria-label"], second["data-still"], second["data-current"] ]
    assert_equal 1, html.scan("<style>").size
    assert_equal 1, html.scan("<script").size
    assert_equal html, render_graphs(<<~ERB), "the output is the same on every render"
      <%= kiln_link_graph graph, current: "b", depth: 1, label: :short, class: "mini", aria: { label: "Nearby" } %>
      <%= kiln_link_graph graph, still: true, id: "map" %>
    ERB
  end

  test "the script and stylesheet carry the request's CSP nonce, or the one given, or none" do
    generated = render_graphs("<%= kiln_link_graph graph %>", nonce: "r4nd0m")
    given = render_graphs(%(<%= kiln_link_graph graph, nonce: "g1ven" %>))
    none = render_graphs("<%= kiln_link_graph graph, nonce: false %>", nonce: "r4nd0m")

    assert_equal 2, generated.scan(/<(?:style|script) nonce="r4nd0m">/).size
    assert_equal 2, given.scan(/<(?:style|script) nonce="g1ven">/).size
    assert_not_includes none, "nonce="
  end

  test "a collection with wikilinks draws its own graph" do
    html = Kiln::Renderer.new(dummy_app, host: "localhost").get("/wiki/fsrs").body
    box = Nokogiri::HTML5(html).at_css(".kiln-graph")

    assert_equal "fsrs", box["data-current"]
    assert_equal %w[study-day card fsrs], JSON.parse(box["data-kiln-graph"])["nodes"].pluck("id")
  end

  private
    def render_graphs(template, nonce: nil)
      env = nonce ? { "action_dispatch.content_security_policy_nonce_generator" => ->(_) { nonce } } : {}
      ApplicationController.renderer.new(env).render(inline: template, locals: { graph: GRAPH })
    end
end
