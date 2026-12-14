require "test_helper"
require "kiln/cli"
require "open3"
require "stringio"

class Kiln::GeneratorTest < Kiln::TestCase
  REPO_ROOT = File.expand_path("../..", __dir__)

  test "CLI prints version, help and errors" do
    out = StringIO.new
    err = StringIO.new

    assert_equal 0, Kiln::CLI.run([ "version" ], out:, err:)
    assert_equal "kiln #{Kiln::VERSION}\n", out.string

    out = StringIO.new
    assert_equal 0, Kiln::CLI.run([ "help" ], out:, err:)
    assert_includes out.string, "kiln new PATH"

    err = StringIO.new
    assert_equal 1, Kiln::CLI.run([ "nope" ], out: StringIO.new, err:)
    assert_includes err.string, "Unknown command: nope"

    err = StringIO.new
    assert_equal 1, Kiln::CLI.run([ "new" ], out: StringIO.new, err:)
    assert_includes err.string, "Usage: kiln new PATH"
  end

  test "refuses to overwrite existing files without --force" do
    dir = tmp_output.join("site")
    assert_equal 0, Kiln::CLI.run([ "new", dir.to_s ], out: StringIO.new, err: StringIO.new)

    err = StringIO.new
    assert_equal 1, Kiln::CLI.run([ "new", dir.to_s ], out: StringIO.new, err:)
    assert_includes err.string, "--force"

    assert_equal 0, Kiln::CLI.run([ "new", dir.to_s, "--force" ], out: StringIO.new, err: StringIO.new)
  end

  test "generates Markdown docs with only three direct dependencies" do
    dir = tmp_output.join("docs")
    assert_equal 0, Kiln::CLI.run([ "new", dir.to_s, "--docs", "--url", "https://docs.example" ],
      out: StringIO.new, err: StringIO.new)

    assert_equal %w[kiln commonmarker puma], dir.join("Gemfile").read.scan(/^gem "([^"]+)"/).flatten
    assert_includes dir.join("config/kiln.rb").read, 'config.url = "https://docs.example"'
    assert dir.join("bin/rails").executable?
    assert_equal [ "index.md" ], dir.join("content/docs").children.map { it.basename.to_s }
  end

  test "a generated docs site exports Markdown pages and navigation" do
    dir = generate_with_local_kiln("docs-app")
    dir.join("content/docs/install.md").write("---\ntitle: Installation\n---\n\n# Installation\n\n[Home](/)\n")

    output, status = run_in_app(dir, "RAILS_ENV" => "production", cmd: [ "bundle", "exec", "bin/rails", "kiln:build" ])
    assert_equal 0, status, output
    assert_includes output, "Kiln build succeeded"

    home = Nokogiri::HTML5(dir.join("dist/index.html").read)
    assert_equal "Documentation", home.at_css("main h1").text
    assert_equal "Installation", home.at_css('nav a[href="/install"]').text

    install = Nokogiri::HTML5(dir.join("dist/install.html").read)
    assert_equal "Home", install.at_css('main a[href="/"]').text
    assert_equal "/install", install.at_css('nav a[aria-current="page"]')["href"]
    assert_not dir.join("dist/index/index.html").exist?
  end

  private
    def generate_with_local_kiln(name)
      dir = tmp_output.join(name)
      Kiln::Generator.new(dir).call

      gemfile = dir.join("Gemfile")
      gemfile.write(gemfile.read.sub(/^gem "kiln".*$/, %(gem "kiln", path: #{REPO_ROOT.inspect})))

      output, status = run_in_app(dir, cmd: [ "bundle", "install", "--local", "--quiet" ])
      assert_equal 0, status, "bundle install --local failed:\n#{output}"
      dir
    end

    def run_in_app(dir, cmd:, **env)
      gem_path = Gem.path.join(File::PATH_SEPARATOR)
      gem_home = Gem.dir
      Bundler.with_unbundled_env do
        env = {
          "GEM_HOME" => gem_home,
          "GEM_PATH" => gem_path,
          "SECRET_KEY_BASE" => nil,
          "RAILS_MASTER_KEY" => nil,
          "KILN_BUILD" => nil,
          **env
        }
        output, status = Open3.capture2e(env, *cmd, chdir: dir.to_s)
        [ output, status.exitstatus ]
      end
    end
end
