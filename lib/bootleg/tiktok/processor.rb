require "colorize"

module Bootleg
  module Tiktok
    class Processor
      # With an archive, posts already in it are skipped, or with force:
      # re-downloaded over their existing files.
      def initialize(config, archive: nil, force: false)
        @config     = config
        @downloader = Downloader.new(config)
        @archive    = archive
        @force      = force
      end

      # Returns :downloaded, or :skipped when the post is already archived.
      def process(url)
        id = UrlValidator.post_id(url)
        return skip(url, id) if skip?(id)

        puts "\n=> Processing: #{url}".cyan
        if UrlValidator.photo?(url)
          process_photo(url)
        else
          process_video(url)
        end
      end

      private

      def process_video(url)
        puts "  Trying HTML extraction...".blue
        data = HtmlExtractor.extract(url)

        if data
          puts "  HTML extraction succeeded".blue
        else
          puts "  Falling back to API...".yellow
          data = normalize_api_video(ApiClient.fetch(url))
        end

        id = data[:video_id]
        return skip(url, id, announce: false) if skip?(id)

        record(id, @downloader.save_video(data, url, base: existing_base(id)))
      end

      def process_photo(url)
        puts "  Fetching photo post via API...".blue
        raw    = ApiClient.fetch(url)
        images = Array(raw["images"]).map(&:to_s).reject(&:empty?)
        raise "API returned no images for #{url}" if images.empty?

        data = normalize_api_photo(raw)
        id   = data[:media_id]
        return skip(url, id, announce: false) if skip?(id)

        record(id, @downloader.save_images(data, images, url, base: existing_base(id)))
      end

      def skip?(id)
        !@force && !id.to_s.empty? && @archive&.include?(id)
      end

      # Short links only reveal the id after the page is fetched, so their
      # "Processing" line is already printed.
      def skip(url, id, announce: true)
        name = File.basename(@archive.base_for(id))
        puts(announce ? "\n=> Already downloaded: #{url} (#{name})".white : "  Already downloaded (#{name})".white)
        :skipped
      end

      # Forced re-downloads keep the existing name, so an edited caption
      # doesn't leave a second copy under a new slug.
      def existing_base(id)
        @force ? @archive&.base_for(id) : nil
      end

      def record(id, base)
        @archive&.add(id, base)
        :downloaded
      end

      def normalize_api_video(raw)
        video_url = api_video_url(raw)
        raise "API returned no video URL for post #{raw["id"]}" if video_url.to_s.empty?

        api_common(raw).merge(video_id: raw["id"].to_s, video_url: video_url)
      end

      def normalize_api_photo(raw)
        api_common(raw).merge(media_id: raw["id"].to_s)
      end

      def api_common(raw)
        author = raw["author"] || {}
        {
          author_id:   (author["uniqueId"] || author["username"]).to_s,
          author_name: author["nickname"].to_s,
          create_time: api_create_time(raw),
          description: raw["desc"].to_s,
          audio:       Audio.from(raw["music"], author["nickname"])
        }
      end

      # The API omits createTime, but a post id carries its creation time in the
      # high 32 bits, which matches the HTML path's createTime for every post in
      # the archive.
      def api_create_time(raw)
        return raw["createTime"].to_i if raw["createTime"]

        raw["id"].to_s.to_i >> 32
      end

      # Current deployments return the URL as a string; older ones nested it
      # under video.playAddr, sometimes as a list.
      def api_video_url(raw)
        video = raw["video"]
        return video if video.is_a?(String)

        addr = video.is_a?(Hash) ? video["playAddr"] : nil
        addr.is_a?(Array) ? addr.first : addr
      end
    end
  end
end
