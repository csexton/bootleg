module Bootleg
  module Youtube
    # YouTube's limits on a video's title and description, checked locally so
    # a bad value is caught before an upload is started (the API only says
    # "invalid or empty video title").
    module Validation
      TITLE_MAX_CHARS       = 100
      DESCRIPTION_MAX_BYTES = 5000

      # A list of problems, empty when both are acceptable.
      def self.errors(title:, description:)
        title       = title.to_s
        description = description.to_s
        errors      = []

        if title.strip.empty?
          errors << "Title is empty"
        elsif title.length > TITLE_MAX_CHARS
          errors << "Title is #{title.length} characters; YouTube allows #{TITLE_MAX_CHARS}"
        end
        errors << "Title must be a single line" if title.include?("\n")
        errors << "Title can't contain < or >" if title.match?(/[<>]/)

        if description.bytesize > DESCRIPTION_MAX_BYTES
          errors << "Description is #{description.bytesize} bytes; YouTube allows #{DESCRIPTION_MAX_BYTES}"
        end
        errors << "Description can't contain < or >" if description.match?(/[<>]/)

        errors
      end
    end
  end
end
