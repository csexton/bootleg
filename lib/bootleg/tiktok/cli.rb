require "optparse"
require "colorize"

module Bootleg
  module Tiktok
    # `bootleg tiktok download|list ...`
    class CLI
      USAGE = <<~USAGE.freeze
        Usage: bootleg tiktok COMMAND [options] URL [URL...]

        Commands:
            download URL [URL...]   Download videos and photo posts not already in the
                                    output directory. A profile URL downloads its
                                    newest posts (see --pages).
            list PROFILE_URL...     Print the video URLs on a profile to stdout
            index [DIR]             Print "date | id | caption" for each downloaded post,
                                    newest first (default: the output directory)

        Download options:
            --output-dir DIR        Directory to save files (default: current directory)
            --force                 Re-download posts already in the output directory,
                                    refreshing their files and sidecars
            --json                  Save sidecar as JSON instead of plain text
            --[no-]username         Include username in filename (default: on)
            --[no-]date             Include date in filename (default: on)
            --[no-]id               Include video ID in filename (default: off)
            --[no-]slug             Include description slug in filename (default: on)

        Profile options (list, and download of a profile URL):
            --pages N               Number of pages to fetch, 15 posts each (default: 1)

            -h, --help              Show this help message

        Config file:
            ./.bootleg.yml or ~/.bootleg.yml, under a "tiktok:" key.
            Supported keys: output_dir, json_sidecar, pages,
                            filename_username, filename_date, filename_id, filename_slug

        Examples:
            bootleg tiktok download https://www.tiktok.com/@user              # newest posts
            bootleg tiktok download --force --pages 5 https://www.tiktok.com/@user
            bootleg tiktok download https://www.tiktok.com/@user/video/123456
            bootleg tiktok download --output-dir ~/Videos/tiktok https://vm.tiktok.com/abc123/
            bootleg tiktok download --no-username --no-date https://...   # slug only
            bootleg tiktok list --pages 3 https://www.tiktok.com/@user
      USAGE

      COMMANDS = %w[download list index].freeze

      def self.start(argv)
        new.start(argv)
      end

      def start(argv)
        argv    = argv.dup
        command = argv.shift

        if command.nil? || %w[-h --help help].include?(command)
          puts USAGE
          return command.nil? ? 1 : 0
        end

        unless COMMANDS.include?(command)
          $stderr.puts "Unknown tiktok command: #{command}".red
          $stderr.puts USAGE
          return 1
        end

        options = parse_options(argv)
        return 0 if options.nil?

        config = Config.load(options)
        return index(argv.first || config.output_dir) if command == "index"

        if argv.empty?
          $stderr.puts USAGE
          return 1
        end

        command == "list" ? list(argv, config) : download(argv, config, force: options[:force])
      rescue Interrupt
        $stderr.puts "\nInterrupted.".yellow
        1
      rescue OptionParser::ParseError => e
        $stderr.puts "#{e.message}\n\n#{USAGE}"
        1
      end

      private

      # Returns nil when --help was handled.
      def parse_options(argv)
        options = {}
        help    = false
        OptionParser.new do |opts|
          opts.on("--output-dir DIR")  { |d| options[:output_dir] = d }
          opts.on("--json")            { options[:json_sidecar] = true }
          opts.on("--force")           { options[:force] = true }
          opts.on("--pages N", Integer) { |n| options[:pages] = n }
          opts.on("--[no-]username")   { |v| options[:filename_username] = v }
          opts.on("--[no-]date")       { |v| options[:filename_date]     = v }
          opts.on("--[no-]id")         { |v| options[:filename_id]       = v }
          opts.on("--[no-]slug")       { |v| options[:filename_slug]     = v }
          opts.on("-h", "--help")      { help = true }
        end.parse!(argv)
        return options unless help

        puts USAGE
        nil
      end

      def download(urls, config, force: false)
        $stderr.puts "Output directory: #{config.output_dir}".white
        archive   = Archive.new(config.output_dir)
        processor = Processor.new(config, archive: archive, force: force)
        errors    = []
        results   = Hash.new(0)

        each_url(expand_profiles(urls, config, errors), errors) do |url|
          processor.process(url).tap { |result| results[result] += 1 }
        end

        $stderr.puts "\n#{results[:downloaded]} downloaded, #{results[:skipped]} already downloaded" \
                     "#{" (use --force to refresh them)" if results[:skipped].positive?}"
        report(errors)
      end

      # Replaces each profile URL with its newest post URLs.
      def expand_profiles(urls, config, errors)
        urls.flat_map do |url|
          next [url] unless UrlValidator.valid?(url) && UrlValidator.profile?(url)

          $stderr.puts "\n=> Listing videos for: #{url}".cyan
          found = ProfileExtractor.extract(url, pages: config.pages)
          if found.empty?
            $stderr.puts "  No videos found".red
            errors << url
          end
          found
        end
      end

      def list(urls, config)
        errors = []
        each_url(urls, errors) do |url|
          raise "#{url} is not a profile URL" unless UrlValidator.profile?(url)

          $stderr.puts "\n=> Listing videos for: #{url}".cyan
          video_urls = ProfileExtractor.extract(url, pages: config.pages)
          raise "No videos found" if video_urls.empty?

          $stderr.puts "  Total: #{video_urls.size} video(s)".green
          video_urls.each { |u| $stdout.puts u }
        end
        report(errors)
      end

      def index(dir)
        unless File.directory?(dir)
          $stderr.puts "Not a directory: #{dir}".red
          return 1
        end

        rows = Archive.new(dir).sidecars.map do |sidecar|
          [sidecar.date.to_s, sidecar.video_id, sidecar.title.tr("\n", " ")[0, 80]]
        end
        rows.sort.reverse_each { |row| $stdout.puts row.join(" | ") }
        0
      end

      # Runs the block for each URL, collecting failures in `errors` so one bad
      # URL doesn't stop the batch. Pauses between URLs that hit the network;
      # a block returning :skipped didn't.
      def each_url(urls, errors)
        fetched = false

        urls.each do |url|
          unless UrlValidator.valid?(url)
            $stderr.puts "Skipping invalid URL: #{url}".red
            errors << url
            next
          end

          begin
            pause if fetched
            fetched = yield(url) != :skipped
          rescue StandardError => e
            fetched = true
            $stderr.puts "  Error: #{e.message}".red
            errors << url
          end
        end
      end

      def pause
        sleep 2
      end

      def report(errors)
        $stderr.puts ""
        if errors.any?
          $stderr.puts "Completed with #{errors.size} error(s):".yellow
          errors.each { |u| $stderr.puts "  - #{u}".red }
          1
        else
          $stderr.puts "Done.".green
          0
        end
      end
    end
  end
end
