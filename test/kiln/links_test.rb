require "test_helper"

class Kiln::LinksTest < Kiln::TestCase
  test "reads href, src and every srcset candidate" do
    img = Nokogiri::HTML5.fragment(%(<img src="/a.png" srcset="/a-1x.png 1x, /a-2x.png 2x">)).at_css("img")
    assert_equal %w[/a.png /a-1x.png /a-2x.png], Kiln::Links.in(img)
  end

  test "reads importmap imports and scopes" do
    json = %({"imports":{"app":"/assets/app.js"},"scopes":{"/x/":{"a":"/assets/a.js"}}})
    assert_equal %w[/assets/app.js /assets/a.js], Kiln::Links.importmap(json)
  end

  test "an invalid importmap gives nil" do
    assert_nil Kiln::Links.importmap("{")
    assert_nil Kiln::Links.importmap("[]")
    assert_nil Kiln::Links.importmap(%({"imports":{"a":1}}))
  end

  test "paths lists what the HTML and CSS files point at, resolved against where each is served" do
    tmp_output.join("docs").mkpath
    tmp_output.join("assets").mkpath
    tmp_output.join("docs/guide.html").write(%(<a href="intro">1</a> <img src="/icon.png"> <a href="https://example.com/x?y#z">2</a> <a href="https://other.com/o">3</a> <a href="#top">4</a> <a href="/図.png">5</a>))
    tmp_output.join("assets/app.css").write(%(a { background: url("../fonts/f.woff2") } @import "/b.css"; b { background: url(data:image/png;base64,AA) }))

    assert_equal %w[/docs/intro /icon.png /x /docs/guide /%E5%9B%B3.png /fonts/f.woff2 /b.css].to_set,
      Kiln::Links.paths(tmp_output, host: "example.com")
  end
end
