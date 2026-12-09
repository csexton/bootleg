require_relative "error"
require_relative "config_file"
require_relative "tiktok"
require_relative "youtube"
require_relative "sync/config"
require_relative "sync/titler"
require_relative "sync/planner"
require_relative "sync/editor"
require_relative "sync/reviewer"
require_relative "sync/plan_file"
require_relative "sync/runner"
require_relative "sync/cli"

module Bootleg
  # Cross-posting in one step: new TikToks downloaded, scheduled and
  # uploaded to YouTube (`bootleg sync`).
  module Sync
  end
end
