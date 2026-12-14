require "optparse"
require_relative "version"
require_relative "generator"

module Kiln
  class CLI
    USAGE = <<~TEXT
      Usage:
        kiln new PATH [options]
        kiln version
        kiln help

      Options for `kiln new`:
        --docs        Markdown docs site with sidebar, table of contents and pager (implies --markdown)
        --markdown    Enable kiln/content with commonmarker
        --tailwind    Add propshaft and tailwindcss-rails
        --hotwire     Add propshaft, importmap-rails, turbo-rails and stimulus-rails
        --url URL     Set config.url in config/kiln.rb
        --force       Overwrite existing files in PATH
    TEXT

    def self.run(argv, out: $stdout, err: $stderr)
      new(out:, err:).run(argv.dup)
    end

    def initialize(out: $stdout, err: $stderr)
      @out = out
      @err = err
    end

    def run(argv)
      command = argv.shift
      case command
      when "new"
        run_new(argv)
      when "version", "-v", "--version"
        @out.puts "kiln #{Kiln::VERSION}"
        0
      when nil, "help", "-h", "--help"
        @out.print USAGE
        0
      else
        @err.puts "Unknown command: #{command}"
        @err.print USAGE
        1
      end
    end

    private
      def run_new(argv)
        options = { docs: false, markdown: false, tailwind: false, hotwire: false, url: nil, force: false }
        parser = OptionParser.new do |opts|
          opts.banner = USAGE
          opts.on("--docs") { options[:docs] = true }
          opts.on("--markdown") { options[:markdown] = true }
          opts.on("--tailwind") { options[:tailwind] = true }
          opts.on("--hotwire") { options[:hotwire] = true }
          opts.on("--url URL") { options[:url] = it }
          opts.on("--force") { options[:force] = true }
          opts.on("-h", "--help") do
            @out.print USAGE
            return 0
          end
        end

        parser.parse!(argv)
        path = argv.shift
        if path.nil? || path.empty? || argv.any?
          @err.puts "Usage: kiln new PATH [options]"
          return 1
        end

        created = Generator.new(path, **options).call
        created.each { @out.puts "  create  #{it}" }
        @out.puts
        @out.puts "Next:"
        @out.puts "  cd #{path}"
        @out.puts "  bundle install"
        @out.puts "  bin/rails server"
        @out.puts "  RAILS_ENV=production bin/rails kiln:build"
        0
      rescue OptionParser::ParseError, Generator::Error => error
        @err.puts "kiln: #{error.message}"
        1
      end
  end
end
