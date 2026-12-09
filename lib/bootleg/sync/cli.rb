require "optparse"
require "colorize"

module Bootleg
  module Sync
    # `bootleg sync [options]`
    class CLI
      USAGE = <<~USAGE.freeze
        Usage: bootleg sync [options]

        Checks the YouTube login (logging in again if it has expired), downloads
        new posts from your TikTok profile, schedules the ones not on YouTube yet
        one a day after the last scheduled video, and uploads them. Videos go in
        monthly batches (batches/YYYY-MM) by publish date. Anything already in a
        batch but not uploaded is uploaded too.

        Options:
            --review                Go through each video: see the TikTok original next
                                    to its YouTube title, description and date, then
                                    accept, edit (in $EDITOR), or skip it
            --plan FILE             Write what would be scheduled to FILE (YAML) for review
                                    outside a terminal; schedules nothing
            --apply FILE            Schedule and upload the videos in a plan FILE, as
                                    edited (doesn't check TikTok)
            --dry-run               Download new posts and show what would be scheduled,
                                    but schedule and upload nothing
            -y, --yes               Don't ask before scheduling and uploading
            --since DATE            Consider posts from DATE on (default: the newest
                                    post already scheduled)
            --no-download           Don't check TikTok; use what's downloaded
            --no-browser            Print the login URL without opening it
            -h, --help              Show this help message

        Config file (.bootleg.yml):
            sync:
              profile: "@someuser"   # TikTok profile to check (required)
              batches_dir: batches   # default: ./batches
            Publish time, timezone and tags come from the youtube: section, and the
            download directory from tiktok: output_dir.

        Examples:
            bootleg sync
            bootleg sync --review
            bootleg sync --dry-run
            bootleg sync --plan plan.yml     # then edit plan.yml
            bootleg sync --apply plan.yml
      USAGE

      def self.start(argv)
        new.start(argv)
      end

      def start(argv)
        options = parse_options(argv.dup)
        return 0 if options.nil?

        Runner.new(sync_config: Config.load, youtube_config: Youtube::Config.load,
                   tiktok_config: Tiktok::Config.load, options: options).run
      rescue OptionParser::ParseError => e
        $stderr.puts "#{e.message}\n\n#{USAGE}"
        1
      rescue Error => e
        $stderr.puts "Error: #{e.message}".red
        1
      rescue Interrupt
        $stderr.puts "\nInterrupted.".yellow
        1
      end

      private

      # Returns nil when --help was handled.
      def parse_options(argv)
        options = {}
        help    = false
        parser  = OptionParser.new do |opts|
          opts.on("--review")        { options[:review] = true }
          opts.on("--plan FILE")     { |v| options[:plan] = v }
          opts.on("--apply FILE")    { |v| options[:apply] = v }
          opts.on("--dry-run")       { options[:dry_run] = true }
          opts.on("-y", "--yes")     { options[:yes] = true }
          opts.on("--since DATE")    { |v| options[:since] = v }
          opts.on("--[no-]download") { |v| options[:download] = v }
          opts.on("--[no-]browser")  { |v| options[:browser] = v }
          opts.on("-h", "--help")    { help = true }
        end
        rest = parser.parse!(argv)
        raise OptionParser::InvalidArgument, rest.join(" ") if rest.any?
        modes = %i[review plan apply].select { |m| options[m] }
        raise OptionParser::InvalidArgument, modes.map { |m| "--#{m}" }.join(" with ") if modes.size > 1
        return options unless help

        puts USAGE
        nil
      end
    end
  end
end
