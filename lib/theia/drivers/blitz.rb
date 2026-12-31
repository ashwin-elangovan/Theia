# frozen_string_literal: true

module Theia
  module Drivers
    # Captures static HTML using the optional native renderer.
    class Blitz < Base
      CAPABILITIES = {
        blitz: {
          supports_js: false, blink_parity: false, supports_full_page: true, supports_network_idle: false,
          supports_selectors: false, supports_headers: false, supports_cookies: false
        }.freeze
      }.freeze

      def capture(request)
        validate_request!(request)
        device = request.device
        bytes = Native.render_html(request.html, device.width, device.height, device.dpr, request.full_page)
        # Static HTML starts at the document origin and supplies no selector-derived masks.
        Capture.new(bytes, nil, [], 0, 0, device.dpr)
      end

      private

      def validate_request!(request)
        # The native build exposes render_html only when it includes the Blitz feature.
        unless Native.respond_to?(:render_html)
          raise UnsupportedEngineError, 'Blitz requires THEIA_BLITZ=1 gem install theia --platform ruby'
        end
        raise UnsupportedCapabilityError, 'Blitz accepts static HTML via html:' unless request.html

        check_capability!(:supports_network_idle, request.wait_for_network_idle)
        if request.wait.positive? || request.wait_for_images
          raise UnsupportedCapabilityError, 'Blitz does not support browser waits'
        end

        check_capability!(:supports_selectors,
                          request.wait_for_selector || request.element_selector || !request.ignore_selectors.empty?)
        check_capability!(:supports_headers, !request.headers.empty?)
        check_capability!(:supports_cookies, !request.cookies.empty?)
      end
    end
  end
end
