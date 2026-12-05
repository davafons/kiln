# The wiki at /wiki: content/wiki/, with [[slug]] links between its pages. Articles come first in
# reading order (their part), then concepts by title.
Kiln::Content.wikilinks(:wiki) { Rails.application.routes.url_helpers.wiki_page_path(it) }
Kiln::Content.order(:wiki, by: [ :kind, :part, :title ])
