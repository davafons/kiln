# The wiki at /wiki: content/wiki/, with [[slug]] links between its pages.
Kiln::Content.wikilinks(:wiki) { Rails.application.routes.url_helpers.wiki_page_path(it) }
