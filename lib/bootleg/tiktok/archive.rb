require "json"

module Bootleg
  module Tiktok
    # The posts already downloaded to a directory, keyed by post id and read
    # from their sidecars.
    class Archive
      def initialize(dir)
        @dir = dir
      end

      # One sidecar per post; a .json only counts when there is no .txt for
      # the same post. Unreadable sidecars are left out.
      def sidecars
        @sidecars ||= begin
          paths = Dir[File.join(@dir, "*.{txt,json}")].sort
          paths = paths.reject { |p| p.end_with?(".json") && paths.include?(p.sub(/\.json\z/, ".txt")) }
          paths.filter_map do |path|
            sidecar = Sidecar.new(path)
            sidecar unless sidecar.video_id.to_s.empty?
          rescue JSON::ParserError
            nil
          end
        end
      end

      def include?(id)
        bases.key?(id.to_s)
      end

      # The existing file path (minus extension) for a post, or nil.
      def base_for(id)
        bases[id.to_s]
      end

      def add(id, base)
        bases[id.to_s] = base
      end

      private

      def bases
        @bases ||= sidecars.each_with_object({}) { |s, h| h[s.video_id] ||= s.base }
      end
    end
  end
end
