module Bootleg
  module Sync
    # Suggests a YouTube title from a TikTok caption. Captions often run their
    # title straight into the first sentence ("Dovetailed stool pt. 5 Cutting
    # the joinery..."), so this looks for the usual shapes:
    #
    #   Dovetailed stool pt. 5 Cutting the...      -> Dovetailed Stool Pt. 5
    #   Pt 3 of Art Deco Dovetails Is there...     -> Art Deco Dovetails Pt. 3
    #   Woodworking Vocab: Witness Mark A few...   -> Woodworking Vocab: Witness Mark
    #   I adore a sharp chisel.  Although...       -> I adore a sharp chisel
    #   Showing off my mallet My friend Kevin...   -> Showing off my mallet
    #
    # It's a suggestion: sync --review exists for the ones it gets wrong.
    module Titler
      MAX = Youtube::Validation::TITLE_MAX_CHARS

      # Emoji and the joiners/selectors that glue them together.
      EMOJI    = /[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}]/
      HASHTAG  = /(?<=\A|\s)#\w+/
      SERIES   = /\A(?<name>[[:alpha:]][[:alpha:]'’\- ]{0,40}?)\s+pt\.?\s*(?<number>\d+)\b/i
      PART_OF  = /\A(?:pt|part)\.?\s*(?<number>\d+)\s+of\s+(?:the\s+)?(?<rest>.+)\z/i
      LABEL    = /\A(?<label>(?:[[:upper:]][[:alpha:]]*\s){0,2}[[:upper:]][[:alpha:]]*):\s*(?<rest>.+)\z/
      SMALL    = %w[a an and as at but by for from in of on or the to with].freeze
      QUOTES   = /[“”"'‘’]/
      # "I", "I'm", "I’d"... start a word with a capital without starting a sentence.
      PRONOUN_I = /\AI(?:\z|['’])/

      def self.suggest(caption)
        text = caption.to_s.gsub(EMOJI, "").gsub(HASHTAG, "").gsub(/\s+/, " ").strip
        return "" if text.empty?

        fit(series(text) || part_of(text) || labelled(text) || sentence(text))
      end

      # "Pt 3 of Art Deco Dovetails Is there..." -> "Art Deco Dovetails Pt. 3"
      def self.part_of(text)
        m = text.match(PART_OF) or return nil
        name = capitalized_run(m[:rest].split(" "))
        name && "#{name} Pt. #{m[:number]}"
      end

      # "Dovetailed stool pt. 5 ..." -> "Dovetailed Stool Pt. 5"
      def self.series(text)
        m = text.match(SERIES) or return nil
        "#{titleize(m[:name].strip)} Pt. #{m[:number]}"
      end

      # "Woodworking Vocab: Witness Mark A few ..." -> "Woodworking Vocab: Witness Mark"
      def self.labelled(text)
        m = text.match(LABEL) or return nil
        term = capitalized_run(m[:rest].split(" "), single_ok: false)
        term && "#{m[:label]}: #{term}"
      end

      # The run of capitalized words a caption opens with, as a name or term.
      # A run ends at a sentence's end; otherwise, when a lowercase word
      # follows it, its last word began the next sentence ("Witness Mark A
      # few" -> "Witness Mark"). With single_ok: false, a lone word followed by
      # lowercase is taken as an ordinary sentence ("Use feeler gauges..."),
      # not a term.
      def self.capitalized_run(words, single_ok: true)
        run = []
        ended = false
        words.each do |word|
          break unless word.sub(/\A#{QUOTES}+/o, "").match?(/\A[[:upper:]]/)

          run << word
          break ended = true if word.match?(/[.!?]#{QUOTES}*\z/o)
        end
        followed = !ended && words.size > run.size
        if followed && run.size > 1
          run.pop
        elsif followed && !single_ok
          return nil
        end

        term = run.map { |w| w.gsub(QUOTES, "").sub(/[[:punct:]]+\z/, "") }.join(" ")
        term.empty? ? nil : term
      end

      # The first sentence, cut where a capitalized word follows a lowercase
      # one (a caption's title running into its body), unless that word
      # comes after a connecting word ("coffee with Filbert"), as names do.
      def self.sentence(text)
        words = text.split(/(?<=[.!?])\s+/).first.split(" ")
        stop  = (1...words.size).find do |i|
          words[i].match?(/\A[[:upper:]]/) && !words[i].match?(PRONOUN_I) &&
            words[i - 1].match?(/\A[[:lower:]].*[[:lower:]]\z/) && !SMALL.include?(words[i - 1])
        end
        words = words[0...stop] if stop
        words.join(" ").sub(/[.,;:\s]+\z/, "")
      end

      def self.titleize(name)
        name.split(" ").each_with_index.map do |word, i|
          i.positive? && SMALL.include?(word.downcase) ? word.downcase : word[0].upcase + word[1..]
        end.join(" ")
      end

      # Shortens to YouTube's limit at a word boundary.
      def self.fit(title)
        return title if title.length <= MAX

        cut = title[0, MAX - 1]
        cut = cut[0...cut.rindex(" ")] if cut.include?(" ")
        "#{cut.sub(/[.,;:\s]+\z/, "")}…"
      end
    end
  end
end
