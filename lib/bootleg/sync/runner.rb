require "colorize"
require "date"

module Bootleg
  module Sync
    # `bootleg sync`: check the YouTube login, download new TikToks, schedule
    # the ones not on YouTube yet (one a day after the last scheduled video,
    # in monthly batches), and upload everything not yet uploaded.
    class Runner
      def initialize(sync_config:, youtube_config:, tiktok_config:, options: {},
                     input: $stdin, out: $stderr, auth: nil, editor: nil, client: nil,
                     today: Date.today, sleeper: ->(s) { sleep s })
        @sync     = sync_config
        @youtube  = youtube_config
        @tiktok   = tiktok_config
        @options  = options
        @input    = input
        @out      = out
        @auth     = auth || Youtube::Auth.new(youtube_config, out: out)
        @editor   = editor || Editor.new
        @client   = client
        @today    = today
        @sleeper  = sleeper
      end

      def run
        return apply(@options[:apply]) if @options[:apply]

        logged_in = check_login
        download unless @options[:download] == false

        step "Looking for posts to schedule"
        planner = Planner.new(archive: Tiktok::Archive.new(@tiktok.output_dir),
                              batches_dir: @sync.batches_dir, since: @options[:since], today: @today)
        plan = planner.plan
        report_leftovers(plan.pending)

        if plan.empty?
          @out.puts "Nothing new to schedule; everything is uploaded.".green
          return 0
        end

        return write_plan(plan, planner) if @options[:plan]

        items = plan.items.empty? ? [] : choose(plan, planner)
        if items.nil?
          @out.puts "\nStopped; nothing was scheduled or uploaded.".yellow
          return 0
        end
        if items.empty? && plan.pending.empty?
          @out.puts "\nNothing to schedule.".yellow
          return 0
        end

        if dry_run?
          @out.puts "\nDry run: nothing was scheduled or uploaded.".yellow
          return 0
        end

        write(items)
        return 1 unless logged_in

        upload((items.map(&:batch_dir) + plan.pending.map(&:batch_dir)).uniq.sort)
      end

      private

      def dry_run?
        @options[:dry_run]
      end

      # --plan and --dry-run only look; neither should open a browser login.
      def looking_only?
        dry_run? || @options[:plan]
      end

      # Checks the login can actually be refreshed, so an expired one is
      # found now rather than video by video. Logs in again if not (unless
      # this is a dry run). Returns whether there's a usable login.
      def check_login
        step "Checking the YouTube login"
        token = @auth.load_token
        if token&.dig("refresh_token")
          begin
            @auth.refresh!(token)
            @out.puts "Logged in.".green
            return true
          rescue Youtube::ApiError
            raise
          rescue Error => e
            @out.puts e.message.yellow
          end
        else
          @out.puts "Not logged in to YouTube.".yellow
        end

        if looking_only?
          @out.puts "(Scheduling would open the YouTube login first.)".yellow
          return false
        end

        @auth.login(open_browser: @options.fetch(:browser, true))
        @out.puts "Logged in.".green
        true
      end

      def download
        url = @sync.profile_url
        step "Checking #{url} for new posts"
        urls = Tiktok::ProfileExtractor.extract(url, pages: @tiktok.pages)
        if urls.empty?
          @out.puts "Couldn't list the profile's posts; scheduling from what's already downloaded.".yellow
          return
        end

        processor = Tiktok::Processor.new(@tiktok, archive: Tiktok::Archive.new(@tiktok.output_dir))
        counts    = Hash.new(0)
        fetched   = false
        urls.each do |post_url|
          @sleeper.call(2) if fetched
          result  = processor.process(post_url)
          fetched = result != :skipped
          counts[result] += 1
        rescue StandardError => e
          fetched = true
          counts[:failed] += 1
          @out.puts "  Error: #{post_url}: #{e.message}".red
        end

        summary = "#{counts[:downloaded]} new, #{counts[:skipped]} already downloaded"
        summary += ", #{counts[:failed]} failed" if counts[:failed].positive?
        @out.puts summary.send(counts[:failed].positive? ? :yellow : :green)
      end

      def report_leftovers(pending)
        return if pending.empty?

        @out.puts "#{pending.size} video(s) already in a batch but not uploaded yet; " \
                  "they'll be uploaded too:".yellow
        pending.each do |p|
          late = Date.iso8601(p.entry.publish_date.to_s) <= @today rescue false
          line = "  #{p.entry.publish_date}  #{p.entry.title}  (#{relative(p.batch_dir)})"
          @out.puts late ? "#{line}  past its publish date; fix schedule.csv".red : line
        end
      end

      # The items to schedule, with dates and batches assigned, or nil if
      # the user stopped.
      def choose(plan, planner)
        if @options[:review]
          review(plan, planner)
        else
          confirm(plan, planner)
        end
      end

      def review(plan, planner)
        unless @input.tty? || @options[:allow_non_tty]
          raise Error, "--review needs an interactive terminal to prompt in; run it in a terminal window, " \
                       "or use --plan FILE and --apply FILE"
        end

        reviewer = Reviewer.new(publish_time: @youtube.publish_time, timezone: @youtube.timezone,
                                input: @input, out: @out, editor: @editor)
        accepted = []
        plan.items.each_with_index do |item, i|
          # Dates close up over skipped videos, so each is shown its real date.
          assign(item, plan.start + accepted.size, planner)
          case reviewer.review(item, i + 1, plan.items.size)
          when :accept then accepted << item
          when :quit   then return nil
          end
        end

        show_plan(accepted) unless accepted.empty?
        accepted
      end

      def confirm(plan, planner)
        plan.items.each_with_index { |item, i| assign(item, plan.start + i, planner) }
        show_plan(plan.items)
        unless invalid(plan.items).empty?
          raise Error, "Some titles or descriptions won't be accepted by YouTube; run with --review " \
                       "(or --plan) to fix them"
        end
        return plan.items if dry_run? || @options[:yes]

        @out.print "Schedule and upload #{plan.items.size} video(s)? [y/N] "
        answer = @input.gets.to_s.strip.downcase
        answer.start_with?("y") ? plan.items : nil
      end

      # Prints the items YouTube would reject, and returns them.
      def invalid(items)
        items.select do |item|
          errors = Youtube::Validation.errors(title: item.title, description: item.description)
          @out.puts "  #{item.date}  #{item.title.inspect}: #{errors.join("; ")}".red if errors.any?
          errors.any?
        end
      end

      # --plan: writes the plan for review elsewhere, and schedules nothing.
      def write_plan(plan, planner)
        path = File.expand_path(@options[:plan])
        plan.items.each_with_index { |item, i| assign(item, plan.start + i, planner) }
        PlanFile.write(path, plan.items, start: plan.start, since: @options[:since],
                                         publish_time: @youtube.publish_time, timezone: @youtube.timezone)
        show_plan(plan.items)
        unless invalid(plan.items).empty?
          @out.puts "YouTube won't accept the titles or descriptions above as they are; fix them in the plan.".yellow
        end
        @out.puts "Wrote #{relative(path)}. Edit it, then run:".green
        @out.puts "  bootleg sync --apply #{relative(path)}"
        0
      end

      # --apply: schedules and uploads the videos in a plan file, as edited.
      # Refuses if the batches have changed since the plan was made, rather
      # than give out dates other than the ones that were reviewed.
      def apply(path)
        path      = File.expand_path(path)
        contents  = PlanFile.read(path)
        logged_in = check_login

        step "Checking #{relative(path)} against the batches"
        planner   = Planner.new(archive: Tiktok::Archive.new(@tiktok.output_dir),
                                batches_dir: @sync.batches_dir, since: contents.since, today: @today)
        plan      = planner.plan
        report_leftovers(plan.pending)

        available = plan.items.to_h { |item| [item.base, item] }
        kept      = contents.videos.reject(&:skip)
        posts     = kept.map(&:post)
        if (repeated = posts.select { |p| posts.count(p) > 1 }.uniq).any?
          raise Error, "The plan lists these more than once: #{repeated.map { |p| File.basename(p) }.join(", ")}"
        end
        if (gone = posts.reject { |p| available.key?(p) }).any?
          raise Error, "Already scheduled, or not downloaded: #{gone.map { |p| File.basename(p) }.join(", ")}. " \
                       "Make a new plan with --plan"
        end
        if kept.any? && plan.start != contents.start
          raise Error, "The schedule has changed since this plan was made: the next open date is now " \
                       "#{plan.start}, not #{contents.start}. Make a new plan with --plan"
        end

        items = kept.each_with_index.map do |video, i|
          available[video.post].tap do |item|
            item.title       = video.title
            item.description = video.description
            assign(item, plan.start + i, planner)
          end
        end
        show_plan(items) unless items.empty?
        unless invalid(items).empty?
          raise Error, "YouTube won't accept the titles or descriptions above; fix them in #{relative(path)}"
        end
        if items.empty? && plan.pending.empty?
          @out.puts "Nothing to schedule; every video in the plan is skipped.".yellow
          return 0
        end
        if dry_run?
          @out.puts "\nDry run: nothing was scheduled or uploaded.".yellow
          return 0
        end

        write(items)
        return 1 unless logged_in

        upload((items.map(&:batch_dir) + plan.pending.map(&:batch_dir)).uniq.sort)
      end

      def assign(item, date, planner)
        item.date      = date
        item.batch_dir = planner.batch_dir_for(date)
      end

      def show_plan(items)
        @out.puts "\n#{items.size} video(s) to schedule at #{@youtube.publish_time} #{@youtube.timezone}:".bold
        items.each do |item|
          @out.puts "  #{item.date.strftime("%a %Y-%m-%d")}  #{item.title}  (#{relative(item.batch_dir)})"
        end
        @out.puts
      end

      def write(items)
        return if items.empty?

        step "Adding to batches"
        builder = Youtube::ScheduleBuilder.new(@youtube, out: @out)
        items.group_by(&:batch_dir).each do |dir, group|
          additions = group.map do |item|
            Youtube::ScheduleBuilder::Addition.new(base: item.base, title: item.title,
                                                   description: item.description, date: item.date)
          end
          builder.append(additions, dir: dir)
          record_picks(dir, group)
        end
      end

      # Keeps an existing picks.txt in step, so it still describes the batch.
      def record_picks(dir, items)
        path = File.join(dir, "picks.txt")
        return unless File.exist?(path)

        File.open(path, "a") do |f|
          items.each { |item| f.puts "#{relative(item.base)} | #{item.title}" }
        end
      end

      def upload(batch_dirs)
        client = @client || Youtube::Client.new(@auth)
        ok     = true
        batch_dirs.each do |dir|
          step "Uploading #{relative(dir)}"
          schedule = Youtube::Schedule.load(dir)
          summary  = Youtube::BatchUploader.new(schedule: schedule, state: Youtube::UploadState.for(schedule),
                                                config: @youtube, client: client, sleeper: @sleeper).run
          ok &&= summary.ok?
          break if summary.stopped
        end
        ok ? 0 : 1
      end

      def step(message)
        @out.puts "\n==> #{message}".cyan
      end

      def relative(path)
        path.start_with?("#{Dir.pwd}/") ? path.delete_prefix("#{Dir.pwd}/") : path
      end
    end
  end
end
