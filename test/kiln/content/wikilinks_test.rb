require "test_helper"
require "kiln/content"

class Kiln::Content::WikilinksTest < Kiln::TestCase
  setup do
    reset_content!
    Kiln::Content.root = tmp_output
    Kiln::Content.show_drafts = false
    tmp_output.join("notes").mkpath
  end

  teardown { reset_content! }

  test "[[slug]], [[slug|text]], [[slug#anchor]] and [[#anchor]] become links, titled from the entry" do
    write "fsrs.md", "---\ntitle: FSRS & co\n---\n## Model\n\nSee [[card]], [[card|the card]], [[card#states]] and [[#model]].\n"
    write "card.md", "---\ntitle: Card\n---\n## States\n"
    links_on

    assert_equal <<~HTML, notes.find("fsrs").html
      <h2 id="model">Model</h2>
      <p>See <a href="/notes/card" class="wikilink">Card</a>, <a href="/notes/card" class="wikilink">the card</a>, <a href="/notes/card#states" class="wikilink">Card</a> and <a href="/notes/fsrs#model" class="wikilink">FSRS &amp; co</a>.</p>
    HTML
    assert_equal %w[card], notes.find("fsrs").links
    assert_empty notes.find("fsrs").missing_links
  end

  test "text inside code, pre, svg, a, script and comments is left alone, and so is every other byte" do
    html = <<~HTML
      <p class='x'>[[card]] <code>[[card]]</code> <a href="/elsewhere">[[card]]</a></p>
      <pre>[[card]]</pre>
      <svg viewBox="0 0 1 1"><text>[[card]]</text></svg>
      <script>const a = [[1, 2]]; if (a < b) {}</script>
      <!-- [[card]] -->
      <br/><input value="[[card]]">
    HTML
    write "page.html", html
    write "card.md", "Card\n"
    links_on

    assert_equal html.sub("[[card]]", %(<a href="/notes/card" class="wikilink">Card</a>)), notes.find("page").html
  end

  test "a wikilink to an unknown or hidden slug is a missing link, and is reported" do
    write "page.md", "[[nope]], [[draft|a draft]] and [[nope]].\n"
    write "draft.md", "---\ndraft: true\n---\nLater.\n"
    links_on
    page = notes.find("page")

    assert_includes page.html, %(<a href="/notes/nope" class="wikilink missing">nope</a>)
    assert_includes page.html, %(<a href="/notes/draft" class="wikilink missing">a draft</a>)
    assert_equal %w[nope draft], page.missing_links
    assert_empty page.links
  end

  test "links to an anchor the target has no element for are reported, from wikilinks and hrefs" do
    write "page.md", "[[card#states]] [[card#nope]] [[card#figure]] [[#gone]] <a href=\"/notes/card#also-gone\">x</a>\n"
    write "card.html", %(<h2>States</h2>\n<figure id="figure"></figure>\n)
    links_on

    assert_equal %w[card#nope page#gone card#also-gone], notes.find("page").missing_links
  end

  test "links include plain hrefs to an entry's URL, and leave out the entry itself" do
    write "page.html", %(<a href="/notes/card">Card</a> <a href='/notes/fsrs#model'>FSRS</a> <a href="/notes/page">Self</a> <a href="/about">About</a> <a data-href="/notes/other" href="/elsewhere">x</a> [[page]]\n)
    write "card.md", "Card\n"
    write "fsrs.md", "## Model\n"
    write "other.md", "Other\n"
    links_on

    assert_equal %w[card fsrs], notes.find("page").links
  end

  test "backlinks and graph follow the collection's order" do
    write "fsrs.md", "---\nkind: concept\nshort: F\n---\n[[card]] [[card]] [[study]]\n"
    write "card.md", "---\nkind: concept\n---\n[[fsrs]]\n"
    write "study.html", "---\ntitle: Studying\nkind: article\n---\n<p>[[card]] [[gone]]</p>\n"
    links_on

    assert_equal %w[study fsrs], notes.backlinks(notes.find("card")).map(&:slug)
    assert_equal %w[fsrs], notes.backlinks("study").map(&:slug)
    assert_equal({
      nodes: [
        { slug: "study", title: "Studying", url: "/notes/study", kind: "article", short: nil, format: "html" },
        { slug: "fsrs", title: "Fsrs", url: "/notes/fsrs", kind: "concept", short: "F", format: "md" },
        { slug: "card", title: "Card", url: "/notes/card", kind: "concept", short: nil, format: "md" }
      ],
      edges: [ { from: "card", to: "study" }, { from: "card", to: "fsrs" }, { from: "fsrs", to: "study" } ]
    }, notes.graph(:kind, :short, :format))
  end

  test "heading text has the link text, and Markdown with source positions resolves links too" do
    write "page.md", "## See [[card]]\n"
    write "card.md", "---\ntitle: The card\n---\n"
    links_on

    assert_equal [ Kiln::Content::Headings::Heading.new(level: 2, id: "see-card", text: "See The card") ], notes.find("page").headings
    Kiln::Content.source_positions = true
    assert_includes notes.find("page").html, %(data-md-source="#{notes.find("page").path.relative_path_from(Rails.root)}:1:1-1:15">See <a href="/notes/card" class="wikilink">The card</a></h2>)
  end

  test "a translation's wikilinks resolve against the collection's entries" do
    write "card.md", "---\ntitle: Card\n---\n"
    write "fsrs.md", "[[card]]\n"
    write "fsrs.es.md", "[[card|la tarjeta]] [[nope]]\n"
    links_on
    spanish = notes.find("fsrs").translation(:es)

    assert_equal %(<p><a href="/notes/card" class="wikilink">la tarjeta</a> <a href="/notes/nope" class="wikilink missing">nope</a></p>\n), spanish.html
    assert_equal [ %w[card], %w[nope] ], [ spanish.links, spanish.missing_links ]
  end

  test "wikilinks are off unless turned on for the collection" do
    write "page.md", "[[card]]\n"
    write "card.md", "Card\n"

    assert_equal "<p>[[card]]</p>\n", notes.find("page").html
    assert_raises(Kiln::Error) { notes.find("page").links }
    assert_raises(Kiln::Error) { notes.find("page").missing_links }
    assert_raises(Kiln::Error) { notes.graph }
    assert_raises(ArgumentError) { Kiln::Content.wikilinks(:notes) }
  end

  private
    def write(name, text) = tmp_output.join("notes", name).write(text)

    def links_on = Kiln::Content.wikilinks(:notes) { "/notes/#{it}" }

    def notes = Kiln::Content.collection(:notes)
end
