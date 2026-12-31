# frozen_string_literal: true

module Theia
  # Browser defaults shared by screenshot calls. CDP drivers use timeout in
  # seconds for startup, checkout, and browser operations. pool_size limits
  # concurrent checkouts for each distinct set of browser settings.
  class Configuration
    attr_accessor :screenshot_engine, :browser_path, :ws_url, :timeout, :pool_size, :browser_options, :use_system_dns

    def initialize
      @screenshot_engine = :headless_shell
      @browser_path = ENV.fetch('THEIA_BROWSER_PATH', nil)
      @ws_url = ENV.fetch('THEIA_CDP_WS_URL', nil)
      @timeout = 30
      @pool_size = 2
      @browser_options = {}
      @use_system_dns = false
    end
  end
end
