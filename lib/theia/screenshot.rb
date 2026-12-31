# frozen_string_literal: true

require 'uri'

module Theia
  # Routes screenshot requests and maps page coordinates to image pixels.
  module Screenshot
    FORMATS = %i[png jpeg webp avif].freeze

    module_function

    def call(url = nil, html: nil, engine: nil, ws_url: nil, device: :desktop, orientation: :portrait,
             viewport: nil, device_scale_factor: nil, mobile: nil,
             full_page: false, format: :png, quality: 85, freeze_animations: true, wait_for_network_idle: false,
             wait_for_selector: nil, wait: 0, wait_for_images: false, element_selector: nil,
             ignore_selectors: [], headers: {}, cookies: [])
      validate_target!(url, html)
      configuration = Theia.configuration
      engine = (engine || configuration.screenshot_engine).to_s.to_sym
      orientation = orientation.to_s.to_sym
      format = format.to_s.to_sym
      validate_options!(format, quality, wait)
      profile = Devices.fetch(
        device, orientation, viewport: viewport, device_scale_factor: device_scale_factor, mobile: mobile
      )

      request = Drivers::Base::Request.new(
        url: url, html: html, device: profile, orientation: orientation,
        full_page: full_page, format: format, quality: quality, freeze_animations: freeze_animations,
        wait_for_network_idle: wait_for_network_idle, wait_for_selector: wait_for_selector,
        wait: wait, wait_for_images: wait_for_images,
        element_selector: element_selector, ignore_selectors: Array(ignore_selectors),
        headers: headers, cookies: cookies
      )
      capture = driver_for(engine, configuration, ws_url).capture(request)
      result(capture, request, engine)
    end

    def validate_options!(format, quality, wait)
      raise UnsupportedFormatError, "Unsupported screenshot format: #{format}" unless FORMATS.include?(format)
      unless quality.is_a?(Integer) && (1..100).cover?(quality)
        raise ConfigurationError, 'quality must be an integer in 1..100'
      end
      return if wait.is_a?(Numeric) && wait.real? && wait.finite? && wait >= 0

      raise ConfigurationError, 'wait must be a finite, non-negative number of seconds'
    end

    def driver_for(engine, configuration, ws_url)
      return Drivers::Blitz.new(engine: engine) if engine == :blitz
      if Drivers::Cdp::CAPABILITIES.key?(engine)
        return Drivers::Cdp.new(engine: engine, configuration: configuration, ws_url: ws_url)
      end

      raise UnsupportedEngineError, "Unknown screenshot engine: #{engine}"
    end

    def validate_target!(url, html)
      return if url.nil? && html.is_a?(String)
      raise ConfigurationError, 'Provide either a URL or html:' unless url.is_a?(String) && html.nil?

      uri = URI.parse(url)
      return if (uri.is_a?(URI::HTTP) && uri.host) || (uri.scheme == 'file' && uri.path&.start_with?('/'))

      raise ConfigurationError, 'Expected an HTTP(S) or file URL'
    rescue URI::InvalidURIError
      raise ConfigurationError, 'Expected an HTTP(S) or file URL'
    end

    def result(capture, request, engine)
      # Read the actual bitmap dimensions and format from the driver's bytes.
      # Some drivers return a PNG for the native encoder to convert.
      width, height, format = Native.dimensions(capture.bytes)
      bytes = if format == request.format
                capture.bytes.freeze
              else
                ImageCompress.call(capture.bytes, format: request.format, quality: request.quality).bytes
              end
      regions = image_regions(capture, width, height)
      ScreenshotResult.new(bytes: bytes, format: request.format, width: width, height: height, url: capture.url&.freeze,
                           engine: engine, ignored_regions: regions)
    end

    def image_regions(capture, width, height)
      capture.regions.filter_map do |x, y, w, h|
        next unless w.positive? && h.positive?

        # Subtract the crop origin in CSS pixels before applying the device pixel ratio.
        # For example, page x=120 with a crop at x=100 and a ratio of 2 maps to bitmap x=40.
        left, right = pixel_bounds(x - capture.origin_x, w, capture.dpr, width)
        top, bottom = pixel_bounds(y - capture.origin_y, h, capture.dpr, height)
        next unless right > left && bottom > top

        { x: left, y: top, width: right - left, height: bottom - top }.freeze
      end.freeze
    end

    def pixel_bounds(start, length, dpr, limit)
      # Round outward to include partially covered pixels, then clip to the bitmap.
      [(start * dpr).floor.clamp(0, limit), ((start + length) * dpr).ceil.clamp(0, limit)]
    end
  end
end
