require "date"
require "set"

module Bootleg
  module Sync
    # Works out what sync should do by comparing the downloaded TikToks with
    # the batches already built:
    #
    # - new posts: downloaded videos that no batch has a row for, and that are
    #   no older than the newest post already scheduled (so posts from before
    #   cross-posting began, or deliberately left out, don't come back);
    # - the first open publish date: the day after the last one scheduled, or
    #   tomorrow if that's later;
    # - leftovers: rows already in a batch that haven't been uploaded.
    #
    # Schedule rows are matched to posts by slug: a row's video is named
    # "NN-<slug>.mp4" after the post it was copied from.
    class Planner
      Item = Struct.new(:sidecar, :title, :description, :date, :batch_dir, keyword_init: true) do
        def base
          sidecar.base
        end

        def caption
          sidecar.title.to_s
        end
      end

      Pending = Struct.new(:batch_dir, :entry)

      Plan = Struct.new(:items, :start, :pending, keyword_init: true) do
        def empty?
          items.empty? && pending.empty?
        end
      end

      def initialize(archive:, batches_dir:, since: nil, today: Date.today)
        @archive     = archive
        @batches_dir = batches_dir
        @since       = since && Date.iso8601(since.to_s)
        @today       = today
      rescue Date::Error
        raise Error, "--since #{since.inspect} is not YYYY-MM-DD"
      end

      def plan
        Plan.new(items: new_items, start: first_open_date, pending: pending)
      end

      # The batch directory a publish date belongs in: one per month.
      def batch_dir_for(date)
        File.join(@batches_dir, date.strftime("%Y-%m"))
      end

      private

      def schedules
        @schedules ||= Dir[File.join(@batches_dir, "*", Youtube::Schedule::FILENAME)].sort
                                                                                      .map { |p| Youtube::Schedule.load(p) }
      end

      def scheduled_slugs
        @scheduled_slugs ||= schedules.flat_map(&:entries)
                                      .to_set { |e| Youtube::ScheduleBuilder.filename_slug(e.video_filename) }
      end

      def new_items
        cutoff = @since || newest_scheduled_post_date
        unless cutoff
          raise Error, "No scheduled posts found in #{@batches_dir} to start from; " \
                       "pass --since DATE to pick up posts from that date on"
        end

        @archive.sidecars
                .select { |s| post_date(s) && post_date(s) >= cutoff }
                .reject { |s| scheduled?(s) }
                .select { |s| File.exist?(s.video_path) } # photo posts have no video
                .sort_by { |s| [post_date(s), s.base] }
                .map do |s|
                  Item.new(sidecar: s, title: Titler.suggest(s.title),
                           description: Youtube::ScheduleBuilder.description_for(s))
                end
      end

      def scheduled?(sidecar)
        scheduled_slugs.include?(Youtube::ScheduleBuilder.slug(sidecar.base))
      end

      def newest_scheduled_post_date
        @archive.sidecars.select { |s| scheduled?(s) }.filter_map { |s| post_date(s) }.max
      end

      def first_open_date
        last = schedules.flat_map(&:entries).filter_map { |e| parse_date(e.publish_date) }.max
        [last && last + 1, @today + 1].compact.max
      end

      def pending
        schedules.flat_map do |schedule|
          state = Youtube::UploadState.for(schedule)
          schedule.entries.reject { |e| state.uploaded?(e.video_filename) }
                  .map { |e| Pending.new(schedule.dir, e) }
        end
      end

      def post_date(sidecar)
        parse_date(sidecar.date)
      end

      def parse_date(value)
        Date.iso8601(value.to_s.strip)
      rescue Date::Error
        nil
      end
    end
  end
end
