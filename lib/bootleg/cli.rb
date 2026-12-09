require "colorize"

module Bootleg
  # Entry point for the `bootleg` executable. Routes `bootleg <platform> ...`
  # to that platform's CLI; each platform CLI returns an exit status.
  module CLI
    PLATFORMS = {
      "tiktok"  => -> { Tiktok::CLI },
      "youtube" => -> { Youtube::CLI },
      "sync"    => -> { Sync::CLI }
    }.freeze

USAGE = <<~USAGE.freeze
  Usage: bootleg PLATFORM COMMAND [options]
         bootleg sync [options]

  Sync:
      sync                    Download new TikToks, schedule the ones not yet on
                              YouTube, and upload them (--review to check each)

  Platforms:
      tiktok      download    Download videos and photo posts
                  list        List the video URLs on a profile
                  index       List downloaded posts in a directory
      youtube     auth        Log in to YouTube
                  schedule    Build an upload batch from downloaded posts
                  upload      Upload and schedule a batch
                  update-descriptions
                              Push edited descriptions to uploaded videos
                  shorts      List the titles of a channel's newest Shorts

  Options:
      -v, --version           Print the version
      -h, --help              Show this help message

  Run `bootleg PLATFORM --help` for a platform's commands and options.
USAGE

    def self.start(argv)
      argv = argv.dup
      platform = argv.shift

      case platform
      when nil, "-h", "--help", "help"
        puts USAGE
        platform.nil? ? 1 : 0
      when "-v", "--version", "version"
        puts VERSION
        0
      else
        cli = PLATFORMS[platform]
        unless cli
          $stderr.puts "Unknown platform: #{platform}".red
          $stderr.puts USAGE
          return 1
        end
        cli.call.start(argv)
      end
    end
  end
end
