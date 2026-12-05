require "test_helper"

class Kiln::BuildTest < Kiln::TestCase
  def build(pages: Kiln.pages, config: Kiln.config)
    Kiln::Build.new(output: tmp_output, pages:, config:).tap(&:run)
  end

  def read(file) = tmp_output.join(file).read

  test "builds the dummy app" do
    result = build
    assert result.report.success?, result.report.to_s

    %w[
      index.html about.html guide.html posts.html posts/hello-world.html posts/second-post.html
      private.html contact.html es/contact.html ja/contact.html feed.xml health.json ping.txt 404.html
      icon.svg _redirects sitemap.xml robots.txt
    ].each { assert tmp_output.join(it).file?, "expected #{it}" }

    refute tmp_output.join("search").exist?, "skipped route must not be built"
    refute tmp_output.join("not-found").exist?, "404 route is only written as 404.html"
    refute tmp_output.join("up").exist?
  end

  test "pages render the way the browser sees them" do
    build
    home = read("index.html")
    assert_includes home, "<h1>Home</h1>"
    refute_includes home, "dev-panel", "Kiln.building? hides dev-only markup"
    assert_includes read("guide.html"), "there are 2 posts"
    assert_includes read("404.html"), "Not found"
    assert_equal({ "status" => "ok", "posts" => 2 }, JSON.parse(read("health.json")))
    assert_equal "pong", read("ping.txt")
  end

  test "writes referenced assets with their digests" do
    build
    css = Dir[tmp_output.join("assets/application-*.css")].first
    assert css, "stylesheet exported"
    pattern = File.read(css)[%r{/assets/pattern-\w+\.svg}]
    assert tmp_output.join(pattern.delete_prefix("/")).file?, "CSS url() asset exported"
    assert Dir[tmp_output.join("assets/controllers/hello_controller-*.js")].any?, "importmap modules exported"
  end

  test "a precompiling build exports assets without touching public/assets" do
    assets = dummy_app.config.assets
    original = assets.slice(:server, :output_path, :manifest_path)
    assets.server = false
    public_assets = nil
    rendering = ->(html) { public_assets = Rails.root.join("public/assets").exist?; html }

    replace_method(Kiln::Processors::StripCSRF, :call, rendering) { assert build.report.success? }
    assert_equal false, public_assets
    assert Dir[tmp_output.join("assets/application-*.css")].any?
    assert_equal original, assets.slice(:server, :output_path, :manifest_path).merge(server: original[:server])
  ensure
    assets.merge!(original)
  end

  test "redirects, sitemap and manifest" do
    result = build
    assert_equal "/old-about /about 301\n", read("_redirects")

    sitemap = read("sitemap.xml")
    assert_includes sitemap, "<loc>https://example.com/posts/hello-world</loc>"
    refute_includes sitemap, "/private", "noindex pages stay out of the sitemap"
    assert_includes result.report.written, "sitemap.xml"
    assert_equal "User-agent: *\nAllow: /\n\nSitemap: https://example.com/sitemap.xml\n", read("robots.txt")

    assert_equal "posts/hello-world.html", result.manifest.entries["/posts/hello-world"][:file]
    refute tmp_output.join("kiln-manifest.json").exist?, "the manifest is build state, not part of the site"
  end

  test "an app's own robots.txt replaces the generated one" do
    robots = Rails.root.join("public/robots.txt")
    robots.write("User-agent: *\nDisallow: /\n")
    build
    assert_equal "User-agent: *\nDisallow: /\n", read("robots.txt")
  ensure
    robots.delete
  end

  test "route helpers link to the served URL, without a trailing slash" do
    build
    html = read("posts.html")
    assert_includes html, %(href="/posts/hello-world")
    assert_includes html, %(href="/about")
    assert_includes html, %(href="/feed.xml")
    assert_includes html, %(href="/")
  end

  test "a link with a trailing slash fails the build" do
    options = Rails.application.routes.default_url_options
    options[:trailing_slash] = true
    report = build.report

    assert report.failure?
    assert_includes report.errors.map { [ it.kind, it.message, it.path ] }, [ :redirected_link, "/about/ (served at /about)", "/" ]
  ensure
    options.delete(:trailing_slash)
  end

  test "uncovered routes fail the build and name the route" do
    pages = Kiln::Pages.new.tap { it.skip :search }
    report = build(pages:).report

    assert report.failure?
    entry = report.errors.find { it.kind == :uncovered_route }
    assert_match "post", entry.message
  end

  test "a scoped build writes only the pages under the scope, and Kiln.render reaches the rest" do
    pages = Kiln::Pages.new.tap { it.scope "/titles.json", "/feed.xml" }
    config = Kiln::Configuration.new.tap { it.url = Kiln.config.url }
    result = build(pages:, config:)

    assert result.report.success?, result.report.to_s
    assert_equal({ "/about" => "About", "/guide" => "Guide" }, JSON.parse(read("titles.json")))
    assert tmp_output.join("feed.xml").file?
    %w[index.html about.html posts.html posts/hello-world.html].each { assert_not tmp_output.join(it).exist?, "#{it} is outside the scope" }
  end

  test "a scoped build writes the wiki alone, with its wikilinks, headings, backlinks and graph" do
    pages = Kiln::Pages.new.tap do
      it.scope "/wiki"
      it.params :wiki_page, Kiln.pages.sources[:wiki_page]
    end
    config = Kiln::Configuration.new.tap { it.url = Kiln.config.url }
    result = build(pages:, config:)

    assert result.report.success?, result.report.to_s
    assert_equal %w[icon.svg robots.txt sitemap.xml wiki.html wiki/attachment.txt wiki/card.html wiki/fsrs.html wiki/graph.json wiki/study-day.html],
      result.report.written.grep_v(%r{\Aassets/}).sort, "public/ gives only the files under the scope and the ones a page links to"
    assert_includes result.report.written.map { it.sub(/-\h+(?=\.js\z)/, "") }, "assets/turbo.min.js", "the wiki's importmap ships with it"

    fsrs = read("wiki/fsrs.html")
    assert_includes fsrs, %(<a href="/wiki/card" class="wikilink">Card</a>'s history)
    assert_includes fsrs, %(<a href="/wiki/study-day" class="wikilink">study days</a>)
    assert_includes fsrs, %(<a href="/wiki/card#states" class="wikilink">new state</a>)
    assert_includes fsrs, %(<code>[[not-a-link]]</code>)
    assert_includes fsrs, %(<a href="#how-it-works">How it works</a>)
    card = read("wiki/card.html")
    assert_includes card, %(<h2 id="states">States</h2>)
    assert_includes card, %(<text x="1" y="5">[[not-a-link]]</text>)
    assert_includes card, %(<li><a href="/wiki/fsrs">FSRS</a></li>), "fsrs links to card, so card lists it"

    assert_match %r{<a href="/wiki/study-day">Previous: Study day</a>\s*<a href="/wiki/fsrs">Next: FSRS</a>}, card, "the pager follows the wiki's order"
    assert_match %r{<h2>Articles</h2>.*Study day.*<h2>Concepts</h2>.*Card.*FSRS}m, read("wiki.html")

    graph = JSON.parse(read("wiki/graph.json"))
    assert_equal %w[card fsrs study-day], graph["nodes"].map { it["slug"] }.sort
    assert_equal [ %w[card fsrs], %w[fsrs study-day] ], graph["edges"].map { [ it["from"], it["to"] ] }.sort
  end

  test "collects every render error instead of stopping at the first" do
    pages = Kiln::Pages.new.tap do
      it.params :post, -> { [ { slug: "missing-one" }, { slug: "hello-world" }, { slug: "missing-two" } ] }
      it.skip :search
    end
    result = build(pages:)

    render_errors = result.report.errors.select { it.kind == :render }
    assert_equal %w[/posts/missing-one /posts/missing-two], render_errors.map(&:path)
    assert_match "RoutingError", render_errors.first.message
    assert_includes result.report.written, "posts/hello-world.html", "good pages are still rendered"
  end

  test "a page that responds with an error status fails the build" do
    config = Kiln.config.dup
    config.not_found = nil
    report = build(config:).report

    assert_equal [ [ "/not-found", "responded with 404" ] ], report.errors.map { [ it.path, it.message ] }
  end

  test "a 404 page that responds with neither 200 nor 404 fails the build" do
    config = Kiln.config.dup
    config.not_found = "/old-about"
    report = build(config:).report

    assert_includes report.errors.map { [ it.path, it.message ] }, [ "/old-about", "404 page responded with 301" ]
  end

  test "reports broken links found by the verifier" do
    report = Dir.mktmpdir do |dir|
      source = File.join(dir, "broken.html")
      File.write(source, %(<a href="/missing">Missing</a>))
      config = Kiln.config.dup
      config.files = { "broken.html" => source }
      build(config:).report
    end

    assert_equal [ [ "/missing", "/broken" ] ], report.errors.select { it.kind == :broken_link }.map { [ it.message, it.path ] }
  end

  test "reports pages changed since the previous build of the configured output" do
    config = Kiln.config.dup
    config.output = tmp_output.to_s
    build(config:)
    second = build(config:)

    assert_equal({ added: [], removed: [], changed: [] }, second.changes)
    assert Rails.root.join("tmp/kiln-manifest.json").file?
    assert_nil build.changes, "throwaway builds keep no manifest"
  end

  test "copies extra files that aren't routes" do
    config = Kiln.config.dup
    config.files = { "licenses/post.txt" => "app/models/post.rb", "missing.txt" => "nope.txt" }
    assert_equal [ "/missing.txt" ], build(config:).report.errors.select { it.kind == :write }.map(&:path)

    config.files = { "licenses/post.txt" => "app/models/post.rb" }
    assert build(config:).report.success?
    assert_equal Rails.root.join("app/models/post.rb").read, read("licenses/post.txt")
  end

  test "writes CNAME from a string or from the url" do
    config = Kiln.config.dup
    config.cname = "docs.example.com"
    build(config:)
    assert_equal "docs.example.com\n", read("CNAME")

    config.cname = true
    build(config:)
    assert_equal "example.com\n", read("CNAME")

    config.url = nil
    report = build(config:).report
    assert_equal [ "/CNAME" ], report.errors.map(&:path)
    assert_not_includes report.written, "sitemap.xml", "no sitemap without a url"
    assert_not_includes report.written, "robots.txt"
  end

  test "Kiln.building? and the build cache only live during a build" do
    inside = nil
    rendering = ->(html) { inside = Kiln.building?; Kiln.build_cache.fetch(:x) { 1 }; html }
    replace_method(Kiln::Processors::StripCSRF, :call, rendering) { build }

    assert inside
    refute Kiln.building?
    Kiln.building! { assert_equal 2, Kiln.build_cache.fetch(:x) { 2 } }
  end

  test "fails when editor source attributes reach the output" do
    herb = ->(html) { html.sub("<main>", '<main data-herb-source="app/views/x.html.erb:1:1">') }
    report = replace_method(Kiln::Processors::StripCSRF, :call, herb) { build.report }

    errors = report.errors.select { it.kind == :editor_markup }
    assert_equal 1, errors.size
    assert_match "data-herb-*", errors.first.message
    assert_match(/and \d+ more/, errors.first.message)
  end

  test "fails when content source positions reach the output" do
    positioned = ->(html) { html.sub("<main>", '<main data-md-source="content/a.md:1:1-1:2">') }
    report = replace_method(Kiln::Processors::StripCSRF, :call, positioned) { build.report }

    assert_match "data-md-source", report.errors.find { it.kind == :editor_markup }.message
  end

  test "refuses to build with development middleware that injects markup" do
    app = Struct.new(:root, :middleware).new(Rails.root, [ Struct.new(:name).new("Hotwire::Spark::Middleware") ])
    error = assert_raises(Kiln::Error) { Kiln::Build.new(app:, output: tmp_output).run }
    assert_match "Hotwire::Spark::Middleware", error.message
  end

  test "gives an app without a secret_key_base a throwaway one" do
    config = Class.new do
      attr_writer :secret_key_base

      def secret_key_base = @secret_key_base || raise(ArgumentError, "Missing `secret_key_base`")
    end.new
    app = Struct.new(:root, :middleware, :config).new(Rails.root, [], config)
    build = Kiln::Build.new(app:, output: tmp_output)

    build.send(:ensure_secret_key_base)
    assert_equal 128, config.secret_key_base.size
  end

  test "a successful build replaces the output, files from earlier builds included" do
    tmp_output.join("stale.html").write("old")
    assert build.report.success?
    assert_not tmp_output.join("stale.html").exist?
    assert tmp_output.join("index.html").file?
    assert_empty Dir[tmp_output.dirname.join(".#{tmp_output.basename}.kiln-build")]
  end

  test "a failed build leaves the previous output as it was" do
    tmp_output.join("index.html").write("previous")
    pages = Kiln::Pages.new.tap { it.skip :search }
    assert build(pages:).report.failure?

    assert_equal "previous", read("index.html")
    assert_equal [ "index.html" ], Dir.children(tmp_output)
    assert_empty Dir[tmp_output.dirname.join(".#{tmp_output.basename}.kiln-build")]
  end

  test "refuses to wipe the app" do
    assert_raises(Kiln::Error) { Kiln::Build.new(output: Rails.root).run }
    assert_raises(Kiln::Error) { Kiln::Build.new(output: Rails.root.join("..")).run }
  end
end
