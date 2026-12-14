# Changelog

## 0.5.0 (2026-12-14)

- `kiln new PATH` generates a Markdown documentation app with one home page and chapter navigation.
  Generated apps use Kiln, Commonmarker and Puma for local preview. The `--docs` flag is still accepted.
- The generator flags `--markdown`, `--tailwind` and `--hotwire` have been removed. Existing apps can
  still use these integrations.
- The generator tests preserve the bundle's gem paths when checking generated apps in a subprocess.

## 0.4.0 (2026-12-14)

Added:

- `kiln new PATH` CLI generator (`exe/kiln`) writes the smallest Rails 8.1 app that builds with
  Kiln (`railties` and `actionpack`, no database or asset pipeline). Supports `--docs`,
  `--markdown`, `--tailwind`, `--hotwire`, `--url URL` and `--force`.
- `rouge` is now optional in `kiln/content`: without it, fenced code blocks render as plain
  `<pre><code>` while keeping `data-language` and `data-md-source`.

Fixed:

- `Kiln::Assets` and `Kiln::Assets::Compiler` now work in Rails apps without Propshaft
  (`config.assets` absent), instead of raising `NoMethodError` or re-loading Rake tasks in a loop.

## 0.3.0 (2026-12-05)

Added:

- `scope "/wiki"` in `Kiln.pages` builds only the routes under the given path prefixes. Routes
  outside every scope are neither built nor reported as uncovered, and `Kiln::Router#rows` lists
  them with the status `:outside`. `Kiln.render` and the `not_found` page are not limited by it.
  From `public/`, a scoped build copies only the files under a scope and the files a written page
  or stylesheet links to.
- `kiln:build` and `kiln:serve` set `ENV["KILN_BUILD"] = "1"`, so an app can route
  development-only pages in a build (`if Rails.env.local? || ENV["KILN_BUILD"]`) and leave out
  development gems. When the command names a kiln task it is set as Kiln loads, so
  `config/application.rb` sees it after `Bundler.require`.
- `Kiln::Content` collections read `*.html` files beside `*.md`: the body is an HTML fragment used
  as written, with the same frontmatter, filename rules, translations and drafts.
  `Kiln::Content.file` reads `.html` too. Two files with the same slug fail when the collection
  loads.
- `Entry#headings` lists the h2 and h3 headings with their level, id and text. An HTML heading
  without an id gets one made from its text, as commonmarker makes them for Markdown.
- `Kiln::Content.wikilinks(:wiki) { |slug| url }` turns on wikilinks for a collection:
  `[[slug]]`, `[[slug#anchor]]`, `[[slug|text]]` and `[[#anchor]]` become links in `Entry#html`,
  outside `a`, `code`, `pre`, `svg` and similar elements. A link to an unknown slug gets the class
  `missing`. `Entry#links`, `Entry#missing_links`, `Collection#backlinks` and `Collection#graph`
  expose the links as data.
- `kiln_link_graph(collection, current:, depth:, limit:, label:, kind:, still:, nonce:)` draws a
  collection's link graph with an inline script and stylesheet, written once per page and carrying
  the request's CSP nonce. Each node is an HTML link over an `<svg>` of edges, so Turbo, prefetch,
  focus and middle click treat it as any other link, and a Turbo morph keeps the drawing. Nodes can
  be dragged, hovering highlights a node and its neighbours, and dots and labels stay inside the
  box without overlapping. Apps theme it with `--kiln-graph-*` custom properties, and forced
  colours mode uses system colours. It has no dependencies.
- `Kiln::Content.order(:wiki, by: [ :kind, :part, :title ])` sorts a collection by frontmatter
  keys or entry methods instead of newest first. A missing value sorts last and the slug breaks
  ties. `Collection#previous(entry)` and `Collection#next(entry)` return the neighbouring visible
  entry in that order, and `within: { kind: "article" }` skips entries that do not match.

Fixed:

- The link check reads an href with raw non-ASCII characters or spaces as a browser does, so
  `href="#for-食べる"` matches the id `for-食べる` instead of failing as a broken link. The asset
  export reads such URLs too.

## 0.2.1 (2026-11-15)

Added:

- When `url` is set, the build writes `robots.txt`, which allows every crawler and points to
  `sitemap.xml`. A `robots.txt` from a route or `public/` is kept instead.

## 0.2.0 (2026-11-15)

Breaking:

- The `paths` option is removed, and every page URL has no trailing slash. `/about` is written to
  `about.html` instead of `about/index.html`, route helpers return `/about`, and the sitemap lists
  `/about`. Kiln no longer sets `trailing_slash` in `default_url_options`. Relative links between
  pages resolve against the new URLs: from `/posts`, `hello` is `/hello`.
- An HTML response always gets `.html`, also when the last segment has a dot: `/posts/v1.2` is
  written to `posts/v1.2.html` instead of `posts/v1.2`.
- `Kiln::Writer.new` no longer takes `mode:`.

Added:

- A link to a URL the host redirects, such as `/about/` or `/about.html` for `about.html`, fails the
  build as a redirected link.
- `kiln:serve` redirects `/about/` and `/about.html` to `/about`, and `/docs` to `/docs/` when only
  `docs/index.html` exists, with a 307, as Cloudflare does by default.

## 0.1.6 (2026-11-14)

Fixed:

- Markdown renders a line break inside a paragraph as a space, as CommonMark does, instead of
  `<br>`. Commonmarker turns hardbreaks on by default, so files wrapped at a column rendered a
  break at every wrap. Two trailing spaces or a backslash still break the line.

## 0.1.5 (2026-11-13)

Breaking:

- `Kiln::Assets.precompile`, `precompile?` and `check_builds!` move to `Kiln::Assets::Compiler`
  (`precompile` is now `Compiler.run`, which also checks `app/assets/builds`).
  `Kiln::Assets.copy_public` is now `Kiln::Writer#copy_public`.
- `Kiln::Writer.new` takes `report:`, and every file it writes is recorded there.
  `Kiln::Assets.new` takes `writer:` and `host:` instead of `output:` and `config:`.
  `Kiln::Sitemap#write` and `Kiln::Redirects#write` take a writer instead of a directory.
- `Kiln::Report::KINDS` and `Kiln::Build#pages_dsl` and `#previous_manifest` are removed.

Added:

- `kiln_site` in `Kiln::TestHelper` returns the output of one build shared by every test in the
  class. The directory is removed when the test run ends.

Fixed:

- An asset path that resolves outside the output directory is reported as an asset error instead
  of being written there.
- The build summary counts `sitemap.xml`, and counts a copied `public/_redirects` that the build
  extends once.
- `kiln:serve` boots an app without its own secret the way `kiln:build` does, instead of failing
  with "Missing `secret_key_base`" in production.
- A page path that unescapes to invalid UTF-8 is reported as an invalid path.

## 0.1.4 (2026-11-13)

Breaking:

- A production build always compiles assets into a temporary directory. An existing
  `public/assets/.manifest.json` no longer skips the compile, so a stale `public/assets` can't ship
  old assets.

## 0.1.3 (2026-11-08)

Breaking:

- With `paths: :directory`, route helpers add a trailing slash (`about_path` is `/about/`), the URL a
  static host serves `about/index.html` at. Kiln sets `trailing_slash: true` in the app's
  `default_url_options` unless the app sets it. Paths with a dot keep no slash.
- The sitemap lists a page written as `now/index.html` at `/now/` instead of `/now`. Pages written
  as `now.html` keep `/now`.
- Source positions use `data-md-source` instead of `data-tensaku-md`, and
  `Kiln::Content.source_positions` is off until the app turns it on. Kiln no longer checks whether
  Tensaku is loaded: set `Kiln::Content.source_positions = Rails.env.development?`.
- `paginate` is removed. A value list does the same:
  `params :blog_page, page: -> { 2..Post.count.fdiv(10).ceil }`.
- Highlighted code blocks carry the fence's language as `data-language`, also when Rouge has no
  lexer for it. Code that matches `<pre class="highlight ..."><code>` with a regex should select
  `pre.highlight` instead.

- A build writes into `.OUTPUT.kiln-build` next to the output directory and replaces the output
  only when it succeeds. A failed build leaves the previous output, and `tmp/kiln-manifest.json`,
  as they were, instead of a half-written directory.

Added:

- `Kiln.render(path)` returns another page's body as the build writes it, for pages made from other
  pages such as a search index. During a build each page is rendered once, shared between the build
  and every `Kiln.render` call.
- `params :post, -> { ... }, locale: [ nil, "es" ]` combines a source with value lists.
- `Kiln::Content.file(path)` reads one Markdown file outside the content directory, such as a
  README or CONTRIBUTING.md, as an entry with frontmatter, `html` and source positions. It is read
  again when the file changes, and once per build. A name that does not end in `.md` raises
  `ArgumentError`.
- The last line of `kiln:build` names the Rails environment the build ran in.

Fixed:

- `kiln:build` boots an app without its own secret with `SECRET_KEY_BASE_DUMMY`, so gems that read
  `secret_key_base` while booting (turbo-rails) no longer fail the build.

## 0.1.2 (2026-11-07)

Breaking:

- `Kiln.build_cache.fetch` caches only while `Kiln.building?`. Outside a build it runs the block
  every time. `read`, `write` and `delete` are removed.
- `assert_repeatable_build` is removed. Use `kiln_build(repeatable: true) { |output| ... }`.
- In collections, `SLUG.LOCALE.md` (such as `2026-08.es.md`) is a translation of `SLUG.md` instead
  of its own entry. Translations stay out of `all`, `find` and `each`, and a translation without
  its entry fails when the collection loads.
- A collection filename that is only a date, such as `2026-08-01.md`, now sets `published_at`.
- Removed options: `config.verify` (every build verifies), `config.absolute_urls`,
  `config.external_links`, `config.processors`, `config.before_build`, `config.after_build`,
  `config.strip_source_maps` (source maps are always stripped), `config.sitemap` (written whenever
  `url` is set), `config.host=` (the host comes from `url`, else `localhost`), `config.assets`
  (only referenced assets are exported), `config.redirects` (always `_redirects`; the
  `:meta_refresh`, `:both` and `false` modes are gone) and `config.copy_public` (`public/` is always
  copied).
- Removed `Kiln::Processors.apply`, `Kiln::Processors::Context`, `Kiln::Build::Context`, and the
  `AbsoluteUrls` and `ExternalLinks` processors.
- The content layer drops preview tokens: `Collection#find` takes only a slug, and
  `Entry#preview_token` and `Kiln::Content.preview_secret` are removed. Drafts and scheduled
  entries still show in development when Kiln is not building.

Added:

- `params :page, locale: [ nil, "es", "ja" ]` builds every combination of value lists. `nil`
  leaves the key out, for optional segments. A list may be a lambda, called at build time.
- `kiln_build(repeatable: true)` builds twice, fails with the diff when the outputs differ, and
  yields the first output.
- `entry.translation(:es)` and `entry.locale` in the content layer.
- Collection filenames may start with a `YYYY-MM` date, which means the 1st of that month.
- `Kiln::Content::Markdown.render_inline(text)` renders a single paragraph without its `<p>`.
- `config.cname = true` writes `CNAME` with the host from `config.url`.

Fixed:

- A production build precompiles assets into a temporary directory instead of `public/assets`, so
  a development server that boots during the build no longer loads the production manifest.
  Compiled assets are exported from that directory, and the build no longer needs
  `config.public_file_server.enabled`.
- When `app/assets/builds` is created after boot (a fresh checkout without
  `app/assets/builds/.keep`), the build stops with one error that says to track the `.keep` file,
  instead of one missing-asset error per page.

## 0.1.1 (2026-11-07)

- Kiln has two tasks, `kiln:build` and `kiln:serve`. `kiln:verify`, `kiln:routes` and `kiln:check` are removed: every build verifies and reports uncovered routes, and committed output can be checked with `git status --porcelain` after a build.
- `config.verify_skip`: CSS selectors for sample markup (component demos, previews) whose links the
  verifier ignores.
- `kiln:serve` takes `BIND` (default localhost), for process managers that expect 127.0.0.1.
- `config.files` copies files that aren't routes (licenses, verification files) into the output.
- Development builds run the bundle builds hooked into `assets:precompile` (`tailwindcss:build`,
  `javascript:build`, `css:build`) instead of shipping stale bundles.
- The build fails when development middleware that injects markup (Hotwire Spark, web-console,
  rack-mini-profiler) is active.
- The manifest moved from the output to `tmp/kiln-manifest.json`, so it is no longer published.
- LICENSE names the copyright holder.
- A production build of an app without `secret_key_base` uses a throwaway secret instead of failing.
- The build fails when `data-herb-*` or `data-tensaku-*` editor attributes reach the output.
- The content layer renders Markdown with commonmarker instead of Redcarpet: replace `gem "redcarpet"`
  with `gem "commonmarker"`. The HTML changes, for example lists directly under a paragraph become lists and `^` is no longer superscript. Headings keep a plain `id`.
- `Kiln::Content.source_positions` marks rendered Markdown blocks with `data-tensaku-md` source
  positions. On by default only in development with Tensaku loaded, never while building.

## 0.1.0 (2026-11-07)

- First release.
