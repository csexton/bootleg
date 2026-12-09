require "date"
require "yaml"

module Bootleg
  module Sync
    # The file `sync --plan` writes and `sync --apply` reads: the videos sync
    # would schedule, with their dates, original captions, and the YouTube
    # title and description each will get. It's for reviewing outside an
    # interactive terminal: edit the titles and descriptions, set `skip: true`
    # on any to leave out (or delete them), reorder them if you like, then apply.
    #
    # Dates are assigned in file order on apply, one a day from `start`,
    # closing up over skipped videos, so `publishes` is informational.
    module PlanFile
      VERSION = 1

      Video = Struct.new(:post, :title, :description, :skip, keyword_init: true)
      Contents = Struct.new(:start, :since, :videos, keyword_init: true)

      def self.write(path, items, start:, since:, publish_time:, timezone:)
        data = {
          "version"      => VERSION,
          "start"        => start.iso8601,
          "since"        => since&.to_s,
          "publish_time" => publish_time,
          "timezone"     => timezone,
          "videos"       => items.map do |item|
            {
              "post"        => item.base,
              "publishes"   => item.date.iso8601,
              "original"    => item.caption,
              "sound"       => item.sidecar.audio_label,
              "title"       => item.title,
              "description" => item.description,
              "skip"        => false
            }.compact
          end
        }.compact

        File.write(path, header(path) + YAML.dump(data, line_width: -1).delete_prefix("---\n"))
      end

      def self.read(path)
        raise Error, "Plan file not found: #{path}" unless File.exist?(path)

        data = YAML.safe_load_file(path)
        raise Error, "#{path} isn't a sync plan" unless data.is_a?(Hash) && data["videos"].is_a?(Array)
        unless data["version"] == VERSION
          raise Error, "#{path} is a version #{data["version"].inspect} plan; this bootleg reads version #{VERSION}"
        end

        videos = data["videos"].each_with_index.map do |video, i|
          raise Error, "#{path}: video #{i + 1} has no post" unless video.is_a?(Hash) && video["post"]

          Video.new(post: video["post"].to_s, title: video["title"].to_s,
                    description: video["description"].to_s.rstrip, skip: video["skip"] == true)
        end
        Contents.new(start: Date.iso8601(data["start"].to_s), since: data["since"], videos: videos)
      rescue Psych::SyntaxError => e
        raise Error, "#{path} isn't valid YAML: #{e.message}"
      rescue Date::Error
        raise Error, "#{path}: start #{data["start"].inspect} is not YYYY-MM-DD"
      end

      def self.header(path)
        <<~HEADER
          # bootleg sync plan. Nothing is scheduled until it's applied.
          #
          # Edit each video's title and description, set skip: true to leave one
          # out (it comes up again next time), or reorder them. Dates are given out
          # in this order, one a day from start, closing up over skipped videos.
          # "original", "sound" and "publishes" are for reference only.
          #
          # Then schedule and upload with:
          #   bootleg sync --apply #{path}

        HEADER
      end
    end
  end
end
