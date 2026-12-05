class WikiController < ActionController::Base
  layout "wiki"

  def index
    @pages = wiki.all
  end

  def show
    @page = wiki.find(params[:slug])
    @backlinks = wiki.backlinks(@page)
  end

  def graph
    render json: wiki.graph(:kind)
  end

  private
    def wiki = Kiln::Content.collection(:wiki)
end
