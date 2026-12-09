require "colorize"

module Bootleg
  module Sync
    # `sync --review`: walks through the new videos one at a time, showing
    # the TikTok original beside the YouTube title and description it will
    # get, and its publish date. Each can be accepted, edited in $EDITOR,
    # skipped, or the whole review abandoned (nothing is scheduled then).
    #
    # An edit is checked against YouTube's limits when the editor closes. If
    # it fails, the problems are listed and it can be edited again or thrown
    # away; if it passes, the result is shown for a final accept, or another
    # round of editing.
    class Reviewer
      SCISSORS = "# ------------------------ >8 ------------------------".freeze
      SCISSORS_LINE = /^# -+ >8 -+\s*$/

      def initialize(publish_time:, timezone:, input: $stdin, out: $stderr, editor: Editor.new)
        @publish_time = publish_time
        @timezone     = timezone
        @input        = input
        @out          = out
        @editor       = editor
      end

      # Returns :accept (with the item's title/description updated), :skip or :quit.
      def review(item, position, total)
        loop do
          header(item, position, total)
          preview(item, item.title, item.description, edited: false)

          case ask(%w[a e s q])
          when "a"
            errors = Youtube::Validation.errors(title: item.title, description: item.description)
            return :accept if errors.empty?

            show_errors(errors)
          when "e"
            return :accept if edit(item) == :accept
          when "s" then return :skip
          when "q" then return :quit
          end
        end
      end

      # The text handed to the editor: title, blank line, description, then
      # notes below a scissors line that are dropped when it's read back.
      def draft(item, title, description)
        notes = [
          "Edit the YouTube title (first line) and description (after a blank line).",
          "Everything from the line above down is ignored.",
          "",
          "Publishes: #{when_label(item.date)}",
          "Limits: title #{Youtube::Validation::TITLE_MAX_CHARS} characters, description " \
          "#{Youtube::Validation::DESCRIPTION_MAX_BYTES} bytes, no < or > in either.",
          "",
          "Original TikTok caption:",
          *item.caption.lines.map(&:chomp)
        ]
        notes << "Sound: #{item.sidecar.audio_label}" if item.sidecar.audio_label
        "#{title}\n\n#{description}\n#{SCISSORS}\n#{notes.map { |n| "# #{n}".rstrip }.join("\n")}\n"
      end

      # [title, description] from saved draft text.
      def parse(text)
        body  = text.split(SCISSORS_LINE, 2).first.to_s
        lines = body.lines.map(&:chomp)
        lines.shift while lines.first&.strip&.empty?
        title = lines.shift.to_s.strip
        lines.shift while lines.first&.strip&.empty?
        lines.pop while lines.last&.strip&.empty?
        [title, lines.join("\n")]
      end

      private

      # One editing session; loops while the user chooses to edit again.
      # Returns :accept when the edit was confirmed, nil when it was discarded.
      def edit(item)
        title       = item.title
        description = item.description

        loop do
          begin
            title, description = parse(@editor.edit(draft(item, title, description)))
          rescue Error => e
            @out.puts e.message.red
            return nil
          end

          errors = Youtube::Validation.errors(title: title, description: description)
          if errors.any?
            show_errors(errors)
            return nil if ask(%w[e d], labels: { "e" => "[e]dit again", "d" => "[d]iscard changes" }) == "d"
            next
          end

          @out.puts "\n#{"Confirm your changes".bold}"
          preview(item, title, description, edited: true)
          case ask(%w[a e d], labels: { "e" => "[e]dit again", "d" => "[d]iscard changes" })
          when "a"
            item.title       = title
            item.description = description
            return :accept
          when "d"
            return nil
          end
        end
      end

      def header(item, position, total)
        @out.puts "\n#{"── #{position} of #{total} ── #{when_label(item.date)} ".ljust(72, "─").cyan}"
        @out.puts "   #{File.basename(item.base)}".light_black
      end

      def preview(item, title, description, edited:)
        @out.puts "\n#{"Original".bold} (TikTok caption)"
        indent(item.caption)
        @out.puts "  Sound: #{item.sidecar.audio_label}".light_black if item.sidecar.audio_label

        @out.puts "\n#{"Updated".bold} (YouTube)#{" — edited".yellow if edited}"
        length = "(#{title.length}/#{Youtube::Validation::TITLE_MAX_CHARS})"
        length = title.length > Youtube::Validation::TITLE_MAX_CHARS ? length.red : length.light_black
        @out.puts "  Title:       #{title} #{length}"
        @out.puts "  Publishes:   #{when_label(item.date)}"
        @out.puts "  Description:"
        indent(description, "    ")
        @out.puts
      end

      def indent(text, prefix = "  ")
        text = "(empty)" if text.to_s.strip.empty?
        text.to_s.each_line { |line| @out.puts "#{prefix}#{line.chomp}".rstrip }
      end

      def show_errors(errors)
        @out.puts "\n#{"Can't use this yet:".red}"
        errors.each { |e| @out.puts "  - #{e}".red }
      end

      def when_label(date)
        "#{date.strftime("%a %b %-d, %Y")} at #{@publish_time} #{@timezone}"
      end

      LABELS = { "a" => "[a]ccept", "e" => "[e]dit", "s" => "[s]kip", "q" => "[q]uit",
                 "d" => "[d]iscard" }.freeze

      # Prompts until one of `choices` is typed. End of input counts as quit
      # (or discard, where quit isn't offered).
      def ask(choices, labels: {})
        prompt = choices.map { |c| labels.fetch(c) { LABELS.fetch(c) } }.join("  ")
        loop do
          @out.print "#{prompt}: "
          line = @input.gets
          if line.nil?
            @out.puts
            return choices.include?("q") ? "q" : "d"
          end
          choice = line.strip.downcase[0]
          return choice if choices.include?(choice)
        end
      end
    end
  end
end
