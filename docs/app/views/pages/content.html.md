# Markdown

Kiln's Markdown layer renders Markdown views and reads directories of Markdown and HTML files with YAML frontmatter. It is optional and separate from the build, so it also works in an app that runs on a server.

## Setup

```ruby
# Gemfile
gem "commonmarker"
gem "rouge"
```

```ruby
# config/application.rb, after Bundler.require
require "kiln/content"
```

An app that does not require `kiln/content` never loads commonmarker or Rouge.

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

posts.all                     # visible entries, newest first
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
