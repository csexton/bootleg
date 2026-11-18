require "uri"

module Bootleg
  module Tiktok
    module UrlValidator
      PATTERN = %r{\Ahttps?://(www\.|vm\.)?tiktok\.com/}

      def self.valid?(url)
        url.is_a?(String) && PATTERN.match?(url)
      end

      def self.photo?(url)
        url.include?("/photo/")
      end

      def self.profile?(url)
        uri = URI.parse(url)
        uri.path.match?(%r{\A/@[\w.]+/?$})
      rescue URI::InvalidURIError
        false
      end

      # The post id in a full video or photo URL; nil for short (vm.) links.
      def self.post_id(url)
        url[%r{/(?:video|photo)/(\d+)}, 1]
      end
    end
  end
end
