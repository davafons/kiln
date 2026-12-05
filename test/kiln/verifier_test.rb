require "test_helper"

class Kiln::VerifierTest < Kiln::TestCase
  def site(files, skip = [])
    files.each do |file, body|
      tmp_output.join(file).dirname.mkpath
      tmp_output.join(file).write(body)
    end
    config = Kiln::Configuration.new.tap { it.url = "https://example.com"; it.verify_skip = skip }
    Kiln::Verifier.new(tmp_output, config:).verify(Kiln::Report.new)
  end

  def errors(report) = report.errors.map { [ it.kind, it.message, it.path ] }

  test "passes a consistent site" do
    report = site(
      "index.html" => <<~HTML,
        <link rel="stylesheet" href="/assets/app.css">
        <link rel="canonical" href="https://example.com/">
        <a href="now">Now</a> <a href="/now#today">Today</a> <a href="docs/">Docs</a> <a href="#top">Top</a> <a href="#main">Main</a>
        <a href="mailto:me@example.com">Mail</a> <a href="tel:123">Call</a> <a href="javascript:void(0)">JS</a>
        <a href="https://other.com/missing">Out</a> <a href="//cdn.other.com/x.js">CDN</a>
        <img src="data:image/png;base64,AAAA" srcset="/assets/logo.svg 1x, /assets/logo.svg 2x">
        <a href="/old">Old</a> <a href="/about?ref=home">About</a>
        <main id="main"></main>
        <script type="importmap">{"imports": {"app": "/assets/app.js"}, "scopes": {"/assets/": {"x": "/assets/app.js"}}}</script>
      HTML
      "now.html" => %(<h2 id="today">Today</h2><a href="/">Home</a><a name="legacy"></a><a href="#legacy">L</a>),
      "docs/index.html" => %(<a href="../">Home</a> <a href="../now">Now</a>),
      "about.html" => %(<a href="/">Home</a>),
      "assets/app.css" => "",
      "assets/app.js" => "",
      "assets/logo.svg" => "",
      "_redirects" => "/old /now 301\n"
    )

    assert_empty errors(report)
  end

  test "reports broken links, missing anchors and importmap entries once each" do
    report = site(
      "index.html" => <<~HTML,
        <a href="/missing">1</a> <a href="/missing">again</a>
        <a href="https://example.com/gone">2</a>
        <a href="#nope">3</a> <a href="/about#nope">4</a>
        <img srcset="/assets/a.png 1x, /assets/b.png 2x">
        <script type="importmap">{"imports": {"app": "/assets/app.js", "ext": "https://cdn.other.com/x.js"}}</script>
      HTML
      "about.html" => %(<a href="sub">relative</a>),
      "bad/index.html" => %(<script type="importmap">{nope</script>)
    )

    assert_equal [
      [ :broken_link, "/missing", "/" ],
      [ :broken_link, "https://example.com/gone", "/" ],
      [ :missing_anchor, "#nope", "/" ],
      [ :missing_anchor, "/about#nope", "/" ],
      [ :broken_link, "/assets/a.png", "/" ],
      [ :broken_link, "/assets/b.png", "/" ],
      [ :importmap, "/assets/app.js", "/" ],
      [ :broken_link, "sub", "/about" ],
      [ :importmap, "invalid importmap JSON", "/bad/" ]
    ].sort, errors(report).sort
  end

  test "reads hrefs with raw non-ASCII characters and spaces the way a browser does" do
    report = site(
      "index.html" => <<~HTML,
        <a href="#for-食べる">1</a> <a href="/日本語#見出し">2</a> <a href="/%E6%97%A5%E6%9C%AC%E8%AA%9E#%E8%A6%8B%E5%87%BA%E3%81%97">3</a>
        <a href="/a file.txt">4</a> <a href="/日本語#ない">5</a> <a href="/無い">6</a>
        <h2 id="for-食べる">For</h2>
      HTML
      "日本語.html" => %(<h2 id="見出し">Heading</h2>),
      "a file.txt" => ""
    )

    assert_equal [ [ :missing_anchor, "/日本語#ない", "/" ], [ :broken_link, "/無い", "/" ] ].sort, errors(report).sort
  end

  test "reports links to a URL the host redirects" do
    report = site(
      "index.html" => %(<a href="/about/">1</a> <a href="/about.html#team">2</a> <a href="/docs">3</a> <a href="/docs/index.html">4</a>),
      "about.html" => %(<h2 id="team">Team</h2>),
      "docs/index.html" => ""
    )

    assert_equal [
      [ :redirected_link, "/about/ (served at /about)", "/" ],
      [ :redirected_link, "/about.html#team (served at /about)", "/" ],
      [ :redirected_link, "/docs (served at /docs/)", "/" ],
      [ :redirected_link, "/docs/index.html (served at /docs/)", "/" ]
    ].sort, errors(report).sort
  end

  test "ignores links inside verify_skip selectors" do
    report = site({
      "index.html" => <<~HTML
        <div data-example-preview><nav><a href="#general">General</a><a href="/missing">Demo</a></nav></div>
        <a href="#real">Checked</a>
      HTML
    }, [ "[data-example-preview]" ])

    assert_equal [ [ :missing_anchor, "#real", "/" ] ], errors(report)
  end
end
