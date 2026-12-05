Rails.application.routes.draw do
  root "pages#home"
  get "about", to: "pages#about", as: :about
  get "guide", to: "pages#guide", as: :guide
  get "posts", to: "posts#index", as: :posts
  get "posts/:slug", to: "posts#show", as: :post
  get "feed.xml", to: "posts#feed", as: :feed, defaults: { format: :xml }
  get "titles.json", to: "pages#titles", as: :titles, defaults: { format: :json }
  get "health.json", to: "pages#health", as: :health, defaults: { format: :json }
  get "old-about", to: redirect("/about"), as: :old_about
  get "search", to: "pages#search", as: :search
  get "private", to: "pages#private_page", as: :private_page
  get "not-found", to: "pages#not_found", as: :not_found
  scope "(:locale)", locale: /es|ja/ do
    get "contact", to: "pages#contact", as: :contact
  end
  # Development-only, like an app's internal docs. The kiln tasks set KILN_BUILD, so builds include it.
  if Rails.env.local? || ENV["KILN_BUILD"]
    get "dev-notes", to: "pages#dev_notes", as: :dev_notes
    get "wiki", to: "wiki#index", as: :wiki
    get "wiki/graph.json", to: "wiki#graph", as: :wiki_graph, defaults: { format: :json }
    get "wiki/:slug", to: "wiki#show", as: :wiki_page
  end
  mount ->(env) { [ 200, { "content-type" => "text/plain" }, [ "pong" ] ] }, at: "/ping.txt"

  get "up" => "rails/health#show", as: :rails_health_check
end
