require "test_helper"
require "kiln/content"

class Kiln::Content::CollectionTest < Kiln::TestCase
  setup do
    reset_content!
    Kiln::Content.root = Pathname(__dir__).join("fixtures/content")
    Kiln::Content.show_drafts = false
  end

  teardown { reset_content! }

  test "all returns visible entries, newest first" do
    assert_equal %w[second first-post], blog.all.map(&:slug)
    assert_equal %w[second first-post], blog.map(&:slug)
  end

  test "entries" do
    post = blog.find("first-post")

    assert_equal "First post", post.title
    assert_equal Date.new(2024, 1, 10), post.published_at
    assert_equal %w[rails ruby], post.tags
    assert_equal %w[rails ruby], post[:tags]
    assert_equal "# Hello\n\nBody text.\n", post.body
    assert_includes post.html, %(<h1 id="hello">Hello</h1>)
    assert_predicate post.html, :html_safe?
    assert_equal "first-post", post.to_param
    assert_not post.draft?
    assert_raises(NoMethodError) { post.nope }
  end

  test "frontmatter published_at wins and title falls back to the slug" do
    post = blog.find("second")

    assert_equal Date.new(2024, 3, 1), post.published_at
    assert_equal "Second", post.title
    assert_equal :notes, post.category
  end

  test "drafts and scheduled entries are hidden" do
    assert_raises(Kiln::Content::NotFound) { blog.find("draft") }
    assert_raises(Kiln::Content::NotFound) { blog.find("future") }
    assert_nil blog.find_by(slug: "draft")
    assert_equal "second", blog.find_by(slug: "second").slug
  end

  test "show_drafts shows everything" do
    Kiln::Content.show_drafts = true

    assert_equal %w[future second draft first-post], blog.all.map(&:slug)
    assert blog.find("draft").draft?
  end

  test "show_drafts defaults to development only, never while building" do
    Kiln::Content.show_drafts = nil
    assert_not Kiln::Content.show_drafts

    Rails.env = "development"
    assert Kiln::Content.show_drafts
    Kiln.building! { assert_not Kiln::Content.show_drafts }
  ensure
    Rails.env = "test"
  end

  test "source positions count the frontmatter lines" do
    post = blog.find("first-post")
    assert_not_includes post.html, "data-md-source"

    Kiln::Content.source_positions = true
    path = post.path.relative_path_from(Rails.root)
    assert_includes post.html, %(<h1 id="hello" data-md-source="#{path}:5:1-5:7">)
    assert_includes post.html, %(<p data-md-source="#{path}:7:1-7:10">Body text.</p>)
  end

  test "NotFound maps to a 404" do
    assert_equal 404, ActionDispatch::ExceptionWrapper.status_code_for_exception("Kiln::Content::NotFound")
  end

  test "reloads when files change outside a build" do
    Kiln::Content.root = tmp_output
    tmp_output.join("notes").mkpath
    file = tmp_output.join("notes/a.md")
    file.write("one")

    assert_same Kiln::Content.collection("notes"), Kiln::Content.collection("notes")
    assert_equal "one", Kiln::Content.collection(:notes).find("a").body

    file.write("two")
    File.utime(Time.now, Time.now + 10, file)
    assert_equal "two", Kiln::Content.collection("notes").find("a").body

    tmp_output.join("notes/b.md").write("b")
    assert_equal %w[b a], Kiln::Content.collection("notes").map(&:slug)
  end

  test "memoizes in the build cache while building" do
    Kiln::Content.root = tmp_output
    tmp_output.join("notes").mkpath
    file = tmp_output.join("notes/a.md")
    file.write("one")

    Kiln.building! do
      assert_equal "one", Kiln::Content.collection("notes").find("a").body
      file.write("two")
      File.utime(Time.now, Time.now + 10, file)
      assert_equal "one", Kiln::Content.collection("notes").find("a").body
    end
  end

  test "SLUG.LOCALE.md files are translations, not entries" do
    now = Kiln::Content.collection("now")
    august = now.find("2026-08")

    assert_equal %w[2026-08 summer], now.map(&:slug)
    assert_nil august.locale
    assert_raises(Kiln::Content::NotFound) { now.find("2026-08.es") }

    spanish = august.translation(:es)
    assert_equal [ "es", "2026-08", "Agosto" ], [ spanish.locale, spanish.slug, spanish.title ]
    assert_equal "Agosuto.\n", august.translation("ja").body
    assert_nil august.translation(:fr)
    assert_equal "pt-BR", now.find("summer").translation("pt-BR").locale
  end

  test "hidden translations follow show_drafts" do
    summer = Kiln::Content.collection("now").find("summer")
    assert_nil summer.translation(:es)

    Kiln::Content.show_drafts = true
    assert Kiln::Content.collection("now").find("summer").translation(:es).draft?
  end

  test "a translation without its entry fails loudly" do
    Kiln::Content.root = tmp_output
    tmp_output.join("notes").mkpath
    tmp_output.join("notes/a.es.md").write("hola")

    error = assert_raises(ArgumentError) { Kiln::Content.collection("notes") }
    assert_includes error.message, %(no entry has the slug "a")
  end

  test "filename dates may be YYYY-MM-DD or YYYY-MM" do
    now = Kiln::Content.collection("now")
    assert_equal Date.new(2026, 8, 1), now.find("2026-08").published_at
    assert_equal Date.new(2026, 7, 1), now.find("summer").published_at
    assert_equal Date.new(2026, 8, 1), now.find("2026-08").translation(:es).published_at

    Kiln::Content.root = tmp_output
    tmp_output.join("notes").mkpath
    tmp_output.join("notes/2026-13.md").write("x")
    assert_raises(ArgumentError) { Kiln::Content.collection("notes") }
  end

  test "an HTML file is an entry whose body is used as written, with ids added to h2 and h3" do
    notes = write_notes(
      "2026-01-05-diagram.html" => <<~HTML,
        ---
        title: The diagram
        summary: One SVG.
        ---
        <p>Intro &amp; more.</p>
        <h2>How it <em>works</em></h2>
        <svg viewBox='0 0 10 10'><marker id="arrow"></marker></svg>
        <h3 class="x" id='kept'>Kept</h3>
        <H2>Arrow</H2>
        <h4>Not listed</h4>
      HTML
      "plain.md" => "## Plain\n"
    )
    entry = notes.find("diagram")

    assert_equal [ "html", "The diagram", "One SVG.", Date.new(2026, 1, 5) ], [ entry.format, entry.title, entry.summary, entry.published_at ]
    assert_equal <<~HTML, entry.html
      <p>Intro &amp; more.</p>
      <h2 id="how-it-works">How it <em>works</em></h2>
      <svg viewBox='0 0 10 10'><marker id="arrow"></marker></svg>
      <h3 class="x" id='kept'>Kept</h3>
      <H2 id="arrow-1">Arrow</H2>
      <h4>Not listed</h4>
    HTML
    assert_predicate entry.html, :html_safe?
    assert_equal %w[diagram plain], notes.map(&:slug)
  end

  test "headings list h2 and h3 with their level, id and text, for Markdown and HTML" do
    notes = write_notes(
      "a.md" => "# Title\n\n## The `find` method\n\n### Q&amp;A\n\n#### Deep\n\n## The `find` method\n",
      "b.html" => %(<h2 id="x&amp;y">X &amp; <code>Y</code></h2>\n<h3>\n  Spread\n  out\n</h3>\n)
    )
    heading = Kiln::Content::Headings::Heading

    assert_equal [
      heading.new(level: 2, id: "the-find-method", text: "The find method"),
      heading.new(level: 3, id: "qa", text: "Q&A"),
      heading.new(level: 2, id: "the-find-method-1", text: "The find method")
    ], notes.find("a").headings
    assert_equal [
      heading.new(level: 2, id: "x&y", text: "X & Y"),
      heading.new(level: 3, id: "spread-out", text: "Spread out")
    ], notes.find("b").headings
  end

  test "HTML entries have translations and drafts, and no source positions" do
    Kiln::Content.source_positions = true
    notes = write_notes("a.html" => "<p>One</p>\n", "a.es.html" => "<p>Uno</p>\n", "b.html" => "---\ndraft: true\n---\n<p>Two</p>\n")

    assert_equal %w[a], notes.map(&:slug)
    assert_equal "<p>Uno</p>\n", notes.find("a").translation(:es).html
    assert_equal "<p>One</p>\n", notes.find("a").html
  end

  test "two files with the same slug fail loudly" do
    write_files("a.md" => "one", "a.html" => "<p>one</p>")

    error = assert_raises(ArgumentError) { Kiln::Content.collection("notes") }
    assert_includes error.message, %(the same slug "a")
  end

  test "an order replaces newest first: by each attribute in turn, nil last, then by slug" do
    notes = write_notes(
      "2026-01-01-zeta.md" => "---\nkind: concept\ntitle: Zeta\n---\n",
      "alpha.md" => "---\nkind: concept\ntitle: Alpha\n---\n",
      "tour.md" => "---\nkind: article\npart: 2\ntitle: The tour\n---\n",
      "start.md" => "---\nkind: article\npart: 1\ntitle: Start here\n---\n",
      "loose.md" => "---\ntitle: Alpha\n---\n",
      "later.md" => "---\nkind: article\npart: 3\ndraft: true\n---\n"
    )
    assert_equal %w[zeta tour start loose alpha], notes.map(&:slug), "newest first, then by slug descending"

    Kiln::Content.order(:notes, by: [ :kind, :part, :title ])
    assert_equal %w[start tour alpha zeta loose], notes.map(&:slug)

    Kiln::Content.order(:notes, by: :title)
    assert_equal %w[alpha loose start tour zeta], notes.map(&:slug)
    assert_raises(ArgumentError) { Kiln::Content.order(:notes, by: []) }

    Kiln::Content.order(:notes, by: :part)
    write_notes("2026-02-01-mixed.md" => "---\npart: two\n---\n")
    error = assert_raises(ArgumentError) { Kiln::Content.collection(:notes).to_a }
    assert_match "notes entries cannot be ordered by part", error.message
  end

  test "previous and next follow the order, optionally within entries that match" do
    notes = write_notes(
      "a.md" => "---\nkind: article\npart: 1\n---\n",
      "b.md" => "---\nkind: concept\n---\n",
      "c.md" => "---\nkind: article\npart: 2\n---\n"
    )
    Kiln::Content.order(:notes, by: [ :part, :slug ])

    assert_equal [ nil, "c" ], [ notes.previous(notes.find("a")), notes.next("a")&.slug ]
    assert_equal [ "c", nil ], [ notes.previous("b")&.slug, notes.next("b") ]
    assert_equal [ nil, "c" ], [ notes.previous("a", within: { kind: "article" }), notes.next("a", within: { kind: "article" })&.slug ]
    assert_nil notes.next("b", within: { kind: "article" }), "an entry outside within has no neighbours"
    assert_equal "b", notes.next("c", within: { kind: /concept|article/ })&.slug
    assert_nil notes.next("missing")
  end

  test "works as a param source" do
    assert_equal [ { slug: "second" }, { slug: "first-post" } ], blog.map { { slug: it.slug } }
  end

  test "a missing directory is an empty collection" do
    assert_empty Kiln::Content.collection("nope").all
  end

  private
    def blog = Kiln::Content.collection("blog")

    def write_files(files)
      Kiln::Content.root = tmp_output
      tmp_output.join("notes").mkpath
      files.each { |name, text| tmp_output.join("notes", name).write(text) }
    end

    def write_notes(files)
      write_files(files)
      Kiln::Content.collection("notes")
    end
end
