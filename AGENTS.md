# Kiln

Kiln fires a Rails app into a static site: every GET route renders through Rack into plain files.
Use jj for version control; preserve unrelated work and never use mutating Git commands.

- Kiln knows nothing about the app's data. No models, data sources or collections in the core.
- Fail loudly: page-level problems go in the build report, every failure at once, and the task exits non-zero.
- Rendering goes through `Rack::MockRequest` against `Rails.application`, never controller dispatch or `Integration::Session`.
- Builds never write to `public/assets`: a precompile goes to a temp dir, so a dev server of the same app can run during a build.
- Output must stay byte-stable. HTML edits such as CSRF stripping work on strings; never re-serialize a document through Nokogiri.
- Keep the configuration small: add an option only when a site using Kiln needs it.
- `kiln/content`, `kiln/test_helper`, `kiln/cli` and `kiln/generator` stay outside the Zeitwerk loader: production eager loading must not require commonmarker, Minitest or the CLI.
- `test/dummy` is the integration fixture. Its routes feed the coverage check, so every new route needs a param source, a skip, or no params.
- Run `bin/lint` and `bin/test` for code changes. `test/kiln/tasks_test.rb` runs the rake tasks in a production subprocess. The randomized path tests take `KILN_FUZZ_ROUNDS` for more rounds, and `bin/test --seed N` replays a failure. `bin/house-rules` enforces the writing rules a grep can decide. `bin/browser-test` runs the Playwright specs in `test/browser` for the inlined scripts against `test/dummy`; run it when `lib/kiln/content/link_graph.js` or `.css` changes.
- Releases publish from a `vX.Y.Z` tag through trusted publishing. Never run `gem push`, and never tag without the user's approval.
- No AI attribution in commits, pull requests or files.

Design decisions:

- Two tasks: `kiln:build` and `kiln:serve`. Development is `bin/rails server` with the app's own reloading; Kiln adds no dev server.
- Deployable builds run with `RAILS_ENV=production`, which the task cannot set itself. The precompile runs in-process into a temp dir. Development builds run the bundle builds instead.
- Ruby >= 4.0 and Rails >= 8.1. Breaking changes are fine; say so in the CHANGELOG.
- No integrated mode (Kiln never serves the app in production) and no parallel rendering yet.
- Neither Kiln nor Tensaku depends on the other's code. The shared contract is the `data-md-source` format: `path:startLine:startCol-endLine:endCol`, 1-based lines, commonmarker byte columns with an inclusive end, path relative to `Rails.root`, on block elements only, headings without an anchor link. Tell the Tensaku session before changing it.
- No hook runs after a build. A file made from other pages is a route that uses `Kiln.render`.

Writing (README, CHANGELOG, comments):

- Plain, factual sentences. Say what a thing does; no promotional adjectives or filler.
- No em dashes. Use a colon, a full stop, or commas.
- State facts forward, without an account of earlier wording. The history lives in jj.
- Describe verified behavior only, and name what is unsupported or unverified.
