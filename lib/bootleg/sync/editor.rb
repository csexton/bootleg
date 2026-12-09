require "shellwords"
require "tempfile"

module Bootleg
  module Sync
    # Opens text in the user's editor ($VISUAL, then $EDITOR, then vi) and
    # returns what they saved.
    class Editor
      def initialize(command: nil)
        @command = command || [ENV["VISUAL"], ENV["EDITOR"]].find { |c| !c.to_s.strip.empty? } || "vi"
      end

      def edit(text)
        Tempfile.create(["bootleg-review-", ".txt"]) do |file|
          file.write(text)
          file.close
          unless system(*Shellwords.split(@command), file.path)
            raise Error, "The editor (#{@command}) exited with an error"
          end

          File.read(file.path)
        end
      end
    end
  end
end
