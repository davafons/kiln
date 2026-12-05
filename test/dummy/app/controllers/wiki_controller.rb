class WikiController < ActionController::Base
  layout "wiki"
  before_action { @wiki = Kiln::Content.collection(:wiki) }

  def index
  end

  def show
    @page = @wiki.find(params[:slug])
    @backlinks = @wiki.backlinks(@page)
  end

  def graph
    render json: @wiki.graph(:kind)
  end
end
