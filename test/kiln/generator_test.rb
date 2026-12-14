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

  test "writes only the requested optional files and gems" do
    bare = tmp_output.join("bare-site")
    Kiln::Generator.new(bare).call

    gemfile = bare.join("Gemfile").read
    assert_includes gemfile, 'gem "railties"'
    assert_includes gemfile, 'gem "actionpack"'
    assert_not_includes gemfile, 'gem "rails"'
    assert_not_includes gemfile, "propshaft"
    assert_not_includes gemfile, "commonmarker"
    assert bare.join("bin/rails").executable?
    assert bare.join("app/views/pages/home.html.erb").file?
    assert_not bare.join("config/boot.rb").exist?
    assert_not bare.join("config/environments").exist?

    markdown = tmp_output.join("md-site")
    Kiln::Generator.new(markdown, markdown: true, url: "https://md.example").call
    assert_includes markdown.join("Gemfile").read, 'gem "commonmarker"'
    assert_includes markdown.join("config/application.rb").read, 'require "kiln/content"'
    assert_includes markdown.join("config/kiln.rb").read, 'config.url = "https://md.example"'
    assert markdown.join("app/views/pages/home.html.md").file?

    tailwind = tmp_output.join("tw-site")
    Kiln::Generator.new(tailwind, tailwind: true).call
    assert_includes tailwind.join("Gemfile").read, 'gem "propshaft"'
    assert_includes tailwind.join("Gemfile").read, 'gem "tailwindcss-rails"'
    assert tailwind.join("app/assets/builds/.keep").file?
    assert_includes tailwind.join(".gitignore").read, "!/app/assets/builds/.keep"
  end

  test "a generated bare site builds and passes its tests without rails or propshaft" do
    dir = generate_with_local_kiln("bare-app")

    output, status = run_in_app(dir, "RAILS_ENV" => "production", cmd: [ "bundle", "exec", "bin/rails", "kiln:build" ])
    assert_equal 0, status, output
    assert_includes output, "Kiln build succeeded"
    assert dir.join("dist/index.html").file?
    assert dir.join("dist/404.html").file?

    output, status = run_in_app(dir, cmd: [ "bundle", "exec", "bin/rails", "test" ])
    assert_equal 0, status, output
    assert_includes output, "0 failures, 0 errors"
  end

  test "a generated docs site builds and passes its tests without rails, propshaft or rouge" do
    dir = generate_with_local_kiln("docs-app", docs: true)

    assert_not_includes dir.join("Gemfile.lock").read, "propshaft"
    assert_not_includes dir.join("Gemfile.lock").read, "activerecord"
    assert_not_includes dir.join("Gemfile.lock").read, "rouge"

    output, status = run_in_app(dir, "RAILS_ENV" => "production", cmd: [ "bundle", "exec", "bin/rails", "kiln:build" ])
    assert_equal 0, status, output
    assert_includes output, "Kiln build succeeded"
    assert dir.join("dist/index.html").file?
    assert dir.join("dist/getting-started.html").file?
    assert dir.join("dist/docs.css").file?
    assert dir.join("dist/404.html").file?

    output, status = run_in_app(dir, cmd: [ "bundle", "exec", "bin/rails", "test" ])
    assert_equal 0, status, output
    assert_includes output, "0 failures, 0 errors"
  end

  test "a generated docs site with hotwire compiles and exports assets" do
    dir = generate_with_local_kiln("hotwire-docs", docs: true, hotwire: true)

    output, status = run_in_app(dir, "RAILS_ENV" => "production", cmd: [ "bundle", "exec", "bin/rails", "kiln:build" ])
    assert_equal 0, status, output
    assert_includes output, "Kiln build succeeded"
    assert Dir[dir.join("dist/assets/application-*.js")].any?
    assert Dir[dir.join("dist/assets/turbo*.js")].any?

    output, status = run_in_app(dir, cmd: [ "bundle", "exec", "bin/rails", "test" ])
    assert_equal 0, status, output
    assert_includes output, "0 failures, 0 errors"
  end

  private
    def generate_with_local_kiln(name, **options)
      dir = tmp_output.join(name)
      Kiln::Generator.new(dir, **options).call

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
