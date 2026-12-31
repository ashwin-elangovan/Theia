# frozen_string_literal: true

require 'base64'
require 'uri'

module Theia
  module Drivers
    # Captures pages in isolated browser contexts over CDP.
    class Cdp < Base
      CAPABILITIES = {
        headless_shell: { supports_js: true, blink_parity: true, supports_full_page: true }.freeze,
        chrome: { supports_js: true, blink_parity: true, supports_full_page: true }.freeze,
        obscura: { supports_js: true, blink_parity: false, supports_full_page: true }.freeze,
        lightpanda: { supports_js: true, blink_parity: false, supports_full_page: false }.freeze,
        remote_cdp: { supports_js: true, blink_parity: true, supports_full_page: true }.freeze
      }.freeze

      FREEZE_CSS = <<~CSS
        *, *::before, *::after {
          animation-duration: 0s !important;
          animation-delay: 0s !important;
          transition-duration: 0s !important;
          transition-delay: 0s !important;
          caret-color: transparent !important;
        }
      CSS
      IGNORED_RECTS = <<~JS
        function(selectors) {
          return selectors.flatMap(selector => Array.from(document.querySelectorAll(selector), node => {
            const {x, y, width, height} = node.getBoundingClientRect();
            return [x + window.scrollX, y + window.scrollY, width, height];
          }));
        }
      JS
      ELEMENT_RECT = <<~JS
        function(selector) {
          const node = document.querySelector(selector);
          if (!node) return null;
          const {x, y, width, height} = node.getBoundingClientRect();
          return {x: x + window.scrollX, y: y + window.scrollY, width, height};
        }
      JS
      WAIT_FOR_IMAGES = <<~JS
        const [fullPage, done] = arguments;
        const paint = () => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
        async function loadImages() {
          // Scroll once through the initial document to trigger intersection observers.
          // A fixed end point prevents infinite feeds from extending the loop.
          if (fullPage) {
            const {scrollX: left, scrollY: top, innerHeight} = window;
            const height = document.scrollingElement?.scrollHeight || 0;
            try {
              for (let y = 0; y < height; y += Math.max(1, innerHeight)) {
                window.scrollTo({left, top: y, behavior: 'instant'});
                await paint();
              }
            } finally {
              window.scrollTo({left, top, behavior: 'instant'});
            }
          }
          // Broken images should not prevent the rest of the page from being captured.
          await Promise.allSettled(Array.from(document.images, image => {
            if (image.loading === 'lazy') image.loading = 'eager';
            return image.decode();
          }));
          await paint();
        }
        loadImages().then(() => done(true), () => done(false));
      JS

      # Obscura may omit byte counts from network events consumed by Ferrum.
      class ObscuraPage < Ferrum::Page
        def on(name, &block)
          case name
          when 'Network.responseReceived'
            super do |params, *arguments|
              response = params.fetch('response')
              response['encodedDataLength'] ||= 0
              block.call(params, *arguments)
            end
          when 'Network.loadingFinished'
            super do |params, *arguments|
              params['encodedDataLength'] ||= 0
              block.call(params, *arguments)
            end
          else
            super
          end
        end
      end

      Session = Data.define(:browser, :process) do
        def close
          browser.quit
        rescue Ferrum::Error, IOError, SystemCallError
          nil
        ensure
          # Ferrum manages its own Chrome process. Stop an external server here
          # only when this driver launched it.
          process&.stop
        end
      end

      def initialize(engine:, configuration:, ws_url: nil)
        super(engine: engine)
        @path = configuration.browser_path
        @flags = browser_flags(configuration).freeze
        @ws_url = ws_url || configuration.ws_url if %i[remote_cdp obscura lightpanda].include?(engine)
        @size = configuration.pool_size
        @timeout = configuration.timeout
        validate_configuration!
      end

      def capture(request)
        # An element selector defines its own clip and takes precedence over full-page capture.
        full_page = request.full_page && !request.element_selector
        check_capability!(:supports_full_page, full_page)
        pool.with_browser do |browser|
          # Reuse the process while giving each capture its own page and cookies.
          context = browser.contexts.create
          capture_page(create_page(browser, context), request, full_page: full_page)
        ensure
          browser.contexts.dispose(context.id) if context
        end
      rescue Ferrum::TimeoutError, Ferrum::ProcessTimeoutError, Ferrum::ScriptTimeoutError => e
        raise BrowserTimeoutError, e.message
      rescue Ferrum::Error, IOError, SocketError, SystemCallError => e
        raise BrowserError, e.message
      end

      private

      def browser_flags(configuration)
        flags = configuration.browser_options.transform_keys(&:to_s)
        return flags unless %i[chrome headless_shell].include?(@engine) && configuration.use_system_dns

        # Ferrum replaces the entire feature list when a launch flag is supplied.
        defaults = Ferrum::Browser::Options::Chrome.options.to_h
        disabled = flags.fetch('disable-features') { defaults['disable-features'] }
        flags['disable-features'] = (disabled.to_s.split(',') | ['AsyncDns']).join(',')
        flags
      end

      def validate_configuration!
        raise ConfigurationError, 'pool_size must be a positive integer' unless @size.is_a?(Integer) && @size.positive?
        unless @timeout.is_a?(Numeric) && @timeout.finite? && @timeout.positive?
          raise ConfigurationError, 'timeout must be a positive number'
        end
        raise ConfigurationError, 'remote_cdp requires a ws_url' if @engine == :remote_cdp && !@ws_url
        return unless @ws_url

        url = URI.parse(@ws_url.to_s)
        return if %w[ws wss].include?(url.scheme) && url.host

        raise ConfigurationError, 'Expected a ws:// or wss:// CDP URL'
      rescue URI::InvalidURIError
        raise ConfigurationError, 'Expected a ws:// or wss:// CDP URL'
      end

      def pool
        # Session identity includes launch and checkout settings. Otherwise, a
        # later capture could inherit a browser or timeout from another request.
        key = [@engine, @path, @ws_url, @flags, @size, @timeout].freeze
        BrowserPool.fetch(key, size: @size, timeout: @timeout) { start_browser }
      end

      def start_browser
        options = { timeout: @timeout, process_timeout: @timeout, flatten: true }
        case @engine
        when :obscura, :lightpanda
          unless @ws_url
            path = @path || BrowserProcess.executable(@engine.to_s)
            raise BrowserError, "#{@engine} requires a browser_path or ws_url" unless path

            process = BrowserProcess.new(@engine, path, @timeout)
          end
          options[:ws_url] = @ws_url || process.start
        when :remote_cdp
          options[:ws_url] = @ws_url
        else
          configure_chrome(options)
        end
        Session.new(Ferrum::Browser.new(**options), process)
      rescue StandardError
        process&.stop
        raise
      end

      def configure_chrome(options)
        path = @path
        path ||= BrowserProcess.executable('chrome-headless-shell') if @engine == :headless_shell
        options[:browser_path] = path if path
        shell = path && File.basename(path).include?('headless-shell')
        options[:headless] = shell ? true : :new
        options[:browser_options] = @flags
      end

      def create_page(browser, context)
        target = context.create_target
        return target.page if target.session_id && @engine != :obscura

        # Some CDP servers announce a target before its auto-attached session.
        session_id = target.session_id || attach(browser, target)
        session = browser.client.session(session_id)
        page = @engine == :obscura ? ObscuraPage : Ferrum::Page
        target.page = page.new(session, context_id: context.id, target_id: target.id)
      end

      def attach(browser, target)
        browser.command('Target.attachToTarget', targetId: target.id, flatten: true).fetch('sessionId')
      end

      def capture_page(page, request, full_page:)
        apply_device(page, request)
        prepare_navigation(page, request)
        navigate(page, request)
        wait_for_page(page, request, full_page)
        freeze_page(page) if request.freeze_animations

        clip = capture_clip(page, request.element_selector, full_page)
        geometry = page.evaluate('[window.scrollX, window.scrollY, window.devicePixelRatio]')
        regions = request.ignore_selectors.empty? ? [] : page.evaluate_func(IGNORED_RECTS, request.ignore_selectors)
        bytes = capture_bytes(page, request, clip)
        # Ignored rectangles use document coordinates. Record where the bitmap
        # starts in that same space, whether it's a viewport or a supplied clip.
        x, y, dpr = geometry
        x, y = clip.values_at(:x, :y) if clip
        url = page.evaluate('window.location.href') if request.url
        Capture.new(bytes, url, regions, x, y, dpr)
      end

      def navigate(page, request)
        return page.go_to(request.url) unless request.html

        # Obscura and Lightpanda can receive inline HTML through a data URL.
        # Chrome can write the HTML directly into the existing frame.
        if %i[obscura lightpanda].include?(@engine)
          page.go_to("data:text/html;base64,#{Base64.strict_encode64(request.html)}")
        else
          frame_id = page.command('Page.getFrameTree').fetch('frameTree').fetch('frame').fetch('id')
          page.command('Page.setDocumentContent', frameId: frame_id, html: request.html)
        end
      end

      def apply_device(page, request)
        device = request.device
        landscape = request.orientation == :landscape
        screen = { type: landscape ? 'landscapePrimary' : 'portraitPrimary', angle: landscape ? 90 : 0 }
        page.command('Emulation.setDeviceMetricsOverride',
                     width: device.width, height: device.height, deviceScaleFactor: device.dpr,
                     mobile: device.mobile, screenOrientation: screen)
        return unless device.user_agent

        page.command('Network.setUserAgentOverride', userAgent: device.user_agent)
        page.command('Emulation.setTouchEmulationEnabled', enabled: true) if device.mobile
      end

      def prepare_navigation(page, request)
        # Install headers and cookies before navigation so they apply to the first HTTP request.
        page.headers.set(request.headers) unless request.headers.empty?
        return if request.cookies.empty?

        cookies = request.cookies.map do |cookie|
          # CDP expects names such as httpOnly. Use the request URL as the
          # cookie's scope when the caller supplies neither a URL nor a domain.
          values = cookie.transform_keys { |key| key.to_s.gsub(/_([a-z])/) { Regexp.last_match(1).upcase }.to_sym }
          values[:url] = request.url if request.url && !values[:url] && !values[:domain]
          values
        end
        page.command('Network.setCookies', cookies: cookies)
      end

      def wait_for_page(page, request, full_page)
        page.network.wait_for_idle if request.wait_for_network_idle
        wait_for_selector(page, request.wait_for_selector) if request.wait_for_selector
        sleep(request.wait) if request.wait.positive?
        return unless request.wait_for_images
        return if page.evaluate_async(WAIT_FOR_IMAGES, @timeout, full_page)

        raise BrowserError, 'Unable to prepare page images'
      end

      def wait_for_selector(page, selector)
        # The selector wait ends as soon as a matching node exists in the DOM.
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @timeout
        until page.evaluate('document.querySelector(arguments[0]) !== null', selector)
          if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
            raise BrowserTimeoutError, "Timed out waiting for selector #{selector}"
          end

          sleep(0.025)
        end
      end

      def freeze_page(page)
        page.execute(<<~JS, FREEZE_CSS)
          const style = document.createElement('style');
          style.textContent = arguments[0];
          (document.head || document.documentElement).appendChild(style);
        JS
      end

      def capture_clip(page, selector, full_page)
        if selector
          rect = page.evaluate_func(ELEMENT_RECT, selector)
          unless rect&.fetch('width')&.positive? && rect.fetch('height').positive?
            raise BrowserError, "No visible rectangle for selector #{selector}"
          end

          return rect.transform_keys(&:to_sym).merge(scale: 1)
        end
        return unless full_page

        metrics = page.command('Page.getLayoutMetrics')
        # Prefer the explicit CSS geometry and support engines that expose only contentSize.
        size = metrics.fetch('cssContentSize') { metrics.fetch('contentSize') }
        { x: 0, y: 0, width: size.fetch('width'), height: size.fetch('height'), scale: 1 }
      end

      def capture_bytes(page, request, clip)
        # PNG is the lossless intermediate for formats Theia encodes in Rust.
        format = request.format == :jpeg ? 'jpeg' : 'png'
        options = { format: format }
        options[:quality] = request.quality if format == 'jpeg'
        options.merge!(clip: clip, captureBeyondViewport: true) if clip
        data = page.command('Page.captureScreenshot', **options).fetch('data')
        Base64.strict_decode64(data)
      end
    end
  end
end
