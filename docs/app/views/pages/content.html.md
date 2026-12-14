# Markdown

Kiln's Markdown layer renders Markdown views and reads directories of Markdown and HTML files with YAML frontmatter. It is optional and separate from the build, so it also works in an app that runs on a server.

## Setup

```ruby
# Gemfile
gem "commonmarker"
gem "rouge" # optional, for syntax highlighting
```

```ruby
# config/application.rb, after Bundler.require
require "kiln/content"
```

An app that does not require `kiln/content` never loads commonmarker or Rouge. Without `rouge`, fenced code blocks render as plain `<pre><code>` and keep `data-language`.

## Markdown views

A view with the `.md` handler renders through the layout like any other view. `.md.erb` runs ERB first, then Markdown:

```text
app/views/pages/about.html.md
app/views/pages/changelog.html.md.erb
```

Markdown is GitHub Flavored, with tables, strikethrough and autolinks. Raw HTML passes through. Headings get an `id` and no anchor link, so the app decides how to link them.

## Code highlighting

Rouge highlights code blocks with CSS classes and no inline styles, so add a Rouge theme to your stylesheet. `rougify style github` prints one. Each block keeps its fence's language in `data-language`, also when Rouge has no lexer for it:

```html
<pre class="highlight plaintext" data-language="diagram"><code>…</code></pre>
```

## Rendering in Ruby

```ruby
Kiln::Content::Markdown.render("A *short* text.")
# => "<p>A <em>short</em> text.</p>\n"

Kiln::Content::Markdown.render_inline("A *short* text.")
# => "A <em>short</em> text."
```

`render_inline` drops the `<p>` around a single paragraph, for titles and captions. Other text renders as with `render`.

## Collections

A collection is a directory under `content/`. Set `Kiln::Content.root` to use another directory. Each `*.md` and `*.html` file in it is an entry, and `.md.erb` is not read:

```markdown
---
title: Hello
tags: [rails]
---
The first post.
```

```ruby
posts = Kiln::Content.collection("blog")

posts.all                     # visible entries, newest first, or in the collection's order
posts.find("hello")           # raises Kiln::Content::NotFound, which Rails maps to a 404
posts.find_by(slug: "hello")  # or nil

post = posts.find("hello")
post.slug                     # "hello"
post.title                    # frontmatter title, or the slug in title case
post.published_at             # from the frontmatter or the filename, or nil
post.body                     # the Markdown without the frontmatter
post.html                     # the rendered Markdown
post.headings                 # the h2 and h3 headings, see below
post[:tags]                   # any frontmatter key
post.tags                     # the same key by name
```

A collection is `Enumerable` over its visible entries. An entry's `to_param` is its slug, so it can go straight into a route helper. Frontmatter may contain dates, times and symbols.

To build a page for each entry, use a collection in a param source:

```ruby
# config/kiln.rb
Kiln.pages do
  params :post, -> { Kiln::Content.collection("blog").map { { slug: it.slug } } }
end
```

During a build each collection is read once. On a development server it is read again when a file in its directory is added, removed or changed.

## Order

A collection lists its entries newest first. `Kiln::Content.order` sorts one by frontmatter keys or entry methods instead, each key in turn. An entry without a value for a key sorts after the entries that have one, and the slug breaks ties:

```ruby
# config/initializers/wiki.rb
Kiln::Content.order(:wiki, by: [ :kind, :part, :title ])
```

```markdown
---
title: Following a word
kind: article
part: 2
---
```

`all`, `each`, `backlinks` and `graph` follow the order. `previous` and `next` return the visible entry before or after an entry or a slug, or `nil`. `within:` walks only the entries whose attributes match, compared with `===`, so a value can be a string, a regexp or a range:

```ruby
wiki = Kiln::Content.collection(:wiki)
wiki.previous(page)                              # the entry before page, or nil
wiki.next(page, within: { kind: "article" })     # the next article, skipping other kinds
wiki.group_by { it[:kind] }                      # Enumerable keeps the order inside each group
```

Values of one key must compare with each other: an Integer `part` in one file and a String in another raise `ArgumentError`.

## HTML entries

A `*.html` file is an entry whose body is an HTML fragment, for a page built around markup that Markdown cannot hold, such as a hand-drawn SVG. It has the same frontmatter, filename rules, translations and drafts as a Markdown entry. Its `html` is the body as written, except for heading ids:

```html
---
title: How search works
summary: From the query to the result.
---
<p>A query goes through three steps.</p>
<figure><svg viewBox="0 0 780 404">…</svg></figure>
<h2>The resolver</h2>
```

`format` is `"md"` or `"html"`. Two files with the same slug, such as `search.md` and `search.html`, fail when the collection loads.

## Headings

`headings` lists the entry's `h2` and `h3` elements in order, for a table of contents:

```ruby
post.headings
# => [#<data Heading level=2, id="the-resolver", text="The resolver">, ...]
```

`text` has no markup and no entities. Every heading has an `id`. Markdown headings get theirs from commonmarker. An HTML heading keeps its own `id`, and one without gets an `id` made the same way: the text lowercased, without punctuation, with spaces as dashes, and `-1`, `-2` appended when another element already has that `id`. Kiln inserts the attribute into the tag and leaves the rest of the HTML as written.

## Wikilinks

A collection can link its entries to each other with wikilinks, for a wiki or a set of notes. They are off until the app turns them on for a collection, with a block that returns an entry's URL from its slug:

```ruby
# config/initializers/wiki.rb
Kiln::Content.wikilinks(:wiki) { Rails.application.routes.url_helpers.wiki_page_path(it) }
```

Then these become links in `html`, in Markdown and HTML entries:

| Written | Links to | Link text |
|---|---|---|
| `[[fsrs]]` | `/wiki/fsrs` | the entry's title |
| `[[fsrs\|the scheduler]]` | `/wiki/fsrs` | `the scheduler` |
| `[[fsrs#how-it-works]]` | `/wiki/fsrs#how-it-works` | the entry's title |
| `[[#how-it-works]]` | the same entry's `#how-it-works` | the entry's title |

```html
<a href="/wiki/fsrs" class="wikilink">FSRS</a>
<a href="/wiki/nope" class="wikilink missing">nope</a>
```

- A slug that matches no visible entry, such as a draft during a build, still links to its URL, with the class `missing` for the app to style. A build reports that link as broken, and an anchor that does not exist as a missing anchor.
- Text inside `a`, `code`, `pre`, `svg`, `math`, `kbd`, `samp`, `script`, `style`, `textarea`, `template` and comments is left alone, so code can show `[[x]]`.
- Link text is plain text, without markup. In a Markdown table cell, write `[[fsrs\|text]]`, since `|` separates the cells.
- An anchor is an element `id` as written. Heading ids are described in [Headings](#headings).
- A translation's wikilinks go to the same URLs as the entry's.
- Kiln adds the links and nothing else. Styles, and any drawing of the graph, belong to the app.

The links are also data:

```ruby
wiki = Kiln::Content.collection(:wiki)
page = wiki.find("fsrs")

page.links            # => ["card", "study-day"], the slugs of the entries it links to
page.missing_links    # => ["nope", "card#no-such-section"]
wiki.backlinks(page)  # the visible entries that link to it
wiki.graph(:kind)     # nodes and edges, see below
```

`links` counts wikilinks and any `<a href>` equal to an entry's URL, with or without an anchor, and leaves out the entry itself. `missing_links` lists wikilinks to unknown slugs, and links to an entry's anchor that has no element with that `id`. A test can check every page with it:

```ruby
test "every wikilink and anchor resolves" do
  Kiln::Content.collection(:wiki).each { assert_empty it.missing_links, it.slug }
end
```

`graph(*attributes)` returns plain data for the app to render as JSON. Nodes are the visible entries in the collection's order, with `slug`, `title`, `url` and the named attributes: frontmatter keys or entry methods, `nil` when absent. Edges join two entries when either links to the other, once per pair, with `from` and `to` in slug order:

```ruby
def graph
  render json: Kiln::Content.collection(:wiki).graph(:kind)
end
```

```json
{
  "nodes": [ { "slug": "card", "title": "Card", "url": "/wiki/card", "kind": "concept" }, … ],
  "edges": [ { "from": "card", "to": "fsrs" }, … ]
}
```

`links`, `missing_links`, `backlinks` and `graph` raise `Kiln::Error` for a collection without wikilinks.

## Graph view

`kiln_link_graph` draws a collection's link graph as an interactive box of links over an `<svg>` of edges, with no dependencies: a small inline script runs a force simulation, and an inline stylesheet sets defaults that the app themes with CSS custom properties. Kiln registers the helper on every view when `kiln/content` is loaded, and writes nothing until a view calls it.

```erb
<%# the whole wiki %>
<%= kiln_link_graph Kiln::Content.collection(:wiki), label: :short, class: "wiki-map" %>

<%# the page and the pages it links to, or that link to it %>
<%= kiln_link_graph @wiki, current: @page, depth: 1, limit: 16, label: :short %>
```

| Option | Default | What it does |
|---|---|---|
| `current:` | `nil` | The entry (or slug) to emphasise, drawn larger, with `data-current` and `aria-current="page"`. |
| `depth:` | `nil` | With `current:`, keeps only the entries within that many links of it. `nil` draws every entry. |
| `limit:` | `nil` | The most nodes to draw: `current`, then the closest entries, then the best linked. For a hub page that links to everything. |
| `label:` | `nil` | The attribute for node labels, such as `:short`. Without it, labels are titles. |
| `kind:` | `:kind` | The attribute written to `data-kind`, for styling by kind. |
| `still:` | `false` | Settles the layout before painting, as `prefers-reduced-motion: reduce` does. Pass the reader's own motion setting here. |
| `nonce:` | `true` | The CSP nonce for the inline script and stylesheet: `true` for the request's, a string, or `false` for none. |

The first argument is a collection with wikilinks or the Hash from `Collection#graph`. Other options, such as `class`, `id`, `aria` and `data`, are attributes of the box, a `<div role="group">` whose `aria-label` is `Link graph` unless you give one.

In the browser:

- Each node is an HTML `<a>` named by the entry's title, placed over an `<svg>` of edges hidden from assistive technology. Turbo follows it as any other link, and focus rings, middle click and prefetch work as they do on any link.
- The simulation slows to a stop over about five seconds. It runs in a square stretched to the box, so the layout fills a box of any shape, and resizing the box only repaints it. Each dot and label is a box kept inside the graph, and boxes push each other apart, so dots do not overlap.
- Hovering a node, or focusing it with the keyboard, highlights it, its edges and its neighbours, and dims the rest.
- Dragging a node moves it and the graph follows. A drag of more than 4 pixels does not follow the link; a click does.
- Once the layout settles, labels do not overlap. When there is no room, the label of the hovered node, the current node, the hovered node's neighbours and the best-linked nodes are shown first, and the others are hidden until there is.
- With reduced motion the layout is computed before it is painted, and nothing animates.

The script and stylesheet are written once per page, beside the first graph. The script draws every graph on the page, and draws graphs it has not drawn when it runs again or on `turbo:load`, `turbo:render` and `turbo:morph`. The server renders the box empty, so a Turbo refresh by morphing leaves a drawn graph alone while its data, `current` and `still` are the same, and draws it again when they change. The box holds its data as JSON in `data-kiln-graph`, in the graph's order, so a build writes the same bytes every time. A nonce from the request changes on every render, so a build is byte-stable only when the app sets no nonce generator or passes `nonce: false`.

### Styling the graph

The defaults use the text colour: nodes and edges are tints of `currentColor`, and labels sit on a plate in the system `Canvas` colour. These custom properties change them, on the graph or on any ancestor:

| Property | Default | Paints |
|---|---|---|
| `--kiln-graph-node` | `currentColor` at 55% | Node dots. |
| `--kiln-graph-node-current` | `currentColor` | The current node, and the focus ring. |
| `--kiln-graph-edge` | `currentColor` at 22% | Edges. |
| `--kiln-graph-edge-hot` | `currentColor` | The edges of the hovered node. |
| `--kiln-graph-label` | `currentColor` | Labels. |
| `--kiln-graph-label-size` | `11px` | Label font size. |
| `--kiln-graph-halo` | `Canvas` | The ring around dots and the plate under labels. Set it to the graph's background. |
| `--kiln-graph-dim` | `0.25` | The opacity of what is not highlighted while hovering. |

Every default rule is inside `:where()`, so any rule of the app wins. In forced colours mode the graph uses system colours (`CanvasText`, `GrayText`, `Highlight`, `Canvas`) over the app's. The graph is 100% wide and `18rem` tall; set `height` on it to change that. The parts:

| Selector | Element |
|---|---|
| `.kiln-graph` | The box. `[data-dim]` while a node is hovered. |
| `.kiln-graph-node` | A node: an `<a>` whose `::before` is its dot. `[data-kind]`, `[data-current]`, `[data-hot]`. |
| `.kiln-graph-label` | A node's label: a `<span>` in its `<a>`. `[data-hidden]` when it has no room. |
| `.kiln-graph-edges` | The `<svg>` of edges. |
| `.kiln-graph-edge` | An edge: a `<line>`. `[data-hot]`. |

A themed graph, with light and dark colours and articles in green:

```css
.kiln-graph {
  --kiln-graph-node: light-dark(#4a6fd1, #7d9cf0);
  --kiln-graph-node-current: light-dark(#b0532d, #ec8a5c);
  --kiln-graph-edge-hot: light-dark(#3f8f5a, #74c690);
  --kiln-graph-halo: light-dark(#ffffff, #222428);
  background: light-dark(#ffffff, #222428);
  border-radius: 1rem;
  height: 290px;
}
.kiln-graph-node[data-kind="article"] { --kiln-graph-node: light-dark(#3f8f5a, #74c690); }
```

Kiln checks no link drawn by the script: the links come from the same graph as the page's own links, which a build does check.

## Filenames

The filename sets the slug, and can set the date and the locale. The rules are the same for `.html`:

| File | `slug` | `published_at` | `locale` |
|---|---|---|---|
| `hello.md` | `hello` | none | none |
| `2024-05-01-hello.md` | `hello` | 2024-05-01 | none |
| `2024-05-hello.md` | `hello` | 2024-05-01 | none |
| `2026-08.md` | `2026-08` | 2026-08-01 | none |
| `hello.es.md` | `hello` | none | `es` |
| `2026-08.pt-BR.md` | `2026-08` | 2026-08-01 | `pt-BR` |

A `published_at` in the frontmatter wins over the filename. Entries without a date sort last.

## Translations

`SLUG.LOCALE.md` is a translation of the entry with that slug. A locale is two lowercase letters, optionally followed by a dash and two uppercase letters. Translations stay out of `all`, `find` and `each`:

```ruby
post.locale            # nil for SLUG.md, "es" for SLUG.es.md
post.translation(:es)  # the visible SLUG.es.md entry, or nil
```

A translation whose entry does not exist fails when the collection loads.

## Drafts and scheduled entries

Entries with `draft: true` or a future `published_at` are hidden. In development they are visible on `bin/rails server`, so you can preview them, and hidden during a build. Set `Kiln::Content.show_drafts` to `true` or `false` to override that.

## Single files

`Kiln::Content.file(path)` reads one Markdown or HTML file from anywhere, such as the repository's README, as an entry:

```ruby
guide = Kiln::Content.file(Rails.root.join("../CONTRIBUTING.md"))
guide.title
guide.html
guide[:description]
```

Its slug follows the same [filename rules](#filenames). A name that ends in neither `.md` nor `.html` raises `ArgumentError`. The file is read again when it changes, and once per build.

## Source positions

With source positions on, each block rendered from a `.md` view or Markdown entry carries a `data-md-source` attribute, for in-page editors such as [Tensaku](https://tensaku.lostcoords.com):

```ruby
# config/initializers/kiln.rb
Kiln::Content.source_positions = Rails.env.development?
```

```html
<p data-md-source="app/views/pages/about.html.md:3:1-3:42">…</p>
```

- The format is `path:startLine:startCol-endLine:endCol`. The path is relative to `Rails.root`. Lines start at 1, columns are commonmarker byte columns, and the end is inclusive.
- Only these elements carry it: `p`, `h1` to `h6`, `ul`, `ol`, `li`, `blockquote`, `pre`, `table` and `hr`.
- `.md.erb` views get none, because ERB shifts the line numbers.
- It is off until the app turns it on, and always off during a build.
