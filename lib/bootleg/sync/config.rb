module Bootleg
  module Sync
    # Settings under the "sync:" key of .bootleg.yml.
    #
    #   sync:
    #     profile: "@someuser"     # TikTok profile to check (or its URL)
    #     batches_dir: batches     # where the monthly batch directories live
    Config = Struct.new(:profile, :batches_dir, keyword_init: true) do
      def self.load(cli_options = {})
        yaml = ConfigFile.section("sync")
        get  = ->(key, default) { cli_options.fetch(key) { yaml.fetch(key.to_s, default) } }

        new(profile:     get.(:profile, nil),
            batches_dir: File.expand_path(get.(:batches_dir, "batches")))
      end

      # The profile as a URL; "@someuser" and "someuser" are accepted too.
      def profile_url
        value = profile.to_s.strip
        raise Error, "Set sync.profile in .bootleg.yml to the TikTok profile to check" if value.empty?
        return value if value.start_with?("http")

        "https://www.tiktok.com/@#{value.delete_prefix("@")}"
      end
    end
  end
end
