# frozen_string_literal: true

module Theia
  # Viewport, pixel ratio, and user agent presets.
  module Devices
    # Dimensions use CSS pixels. A device pixel ratio of 2 maps each CSS pixel
    # to two bitmap pixels along each axis.
    Device = Data.define(:width, :height, :dpr, :mobile, :user_agent)
    IOS_AGENT = 'Mozilla/5.0 (%s; CPU %s OS 17_0 like Mac OS X) AppleWebKit/605.1.15 ' \
                '(KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'
    ANDROID_TEMPLATE = 'Mozilla/5.0 (Linux; Android 14%s) AppleWebKit/537.36 (KHTML, like Gecko) ' \
                       'Chrome/131.0.0.0 Mobile Safari/537.36'
    ANDROID_AGENT = format(ANDROID_TEMPLATE, '; Pixel 8').freeze
    IPHONE_AGENT = format(IOS_AGENT, 'iPhone', 'iPhone').freeze
    PRESETS = {
      desktop: Device.new(1440, 900, 1.0, false, nil),
      desktop_hd: Device.new(1920, 1080, 1.0, false, nil),
      mobile: Device.new(390, 844, 3.0, true, nil),
      tablet: Device.new(768, 1024, 2.0, true, nil),
      iphone: Device.new(430, 932, 3.0, true, IPHONE_AGENT),
      android: Device.new(360, 800, 3.0, true, format(ANDROID_TEMPLATE, '').freeze),
      iphone_15_pro: Device.new(393, 852, 3.0, true, IPHONE_AGENT),
      pixel_8: Device.new(412, 915, 2.625, true, ANDROID_AGENT),
      ipad_pro: Device.new(1024, 1366, 2.0, true, format(IOS_AGENT, 'iPad', 'iPhone').freeze)
    }.freeze

    def self.fetch(name, orientation, viewport: nil, device_scale_factor: nil, mobile: nil)
      device = PRESETS.fetch(name.to_s.to_sym) { raise ConfigurationError, "Unknown device: #{name}" }
      device = device.with(**dimensions(viewport)) unless viewport.nil?
      device = device.with(dpr: scale_factor(device_scale_factor)) unless device_scale_factor.nil?
      unless mobile.nil?
        raise ConfigurationError, 'mobile must be true or false' unless [true, false].include?(mobile)

        device = device.with(mobile: mobile)
      end

      case orientation.to_s
      when 'portrait' then device
      when 'landscape' then device.with(width: device.height, height: device.width)
      else raise ConfigurationError, "Unknown orientation: #{orientation}"
      end
    end

    def self.dimensions(viewport)
      if viewport.is_a?(Hash) && viewport.size == 2
        width, height = viewport.transform_keys(&:to_s).values_at('width', 'height')
        return { width: width, height: height } if [width, height].all? { |n| n.is_a?(Integer) && n.positive? }
      end

      raise ConfigurationError, 'viewport must contain positive integer width and height'
    end

    def self.scale_factor(value)
      if value.is_a?(Numeric) && value.real?
        scale = value.to_f
        return scale if scale.finite? && scale.positive?
      end

      raise ConfigurationError, 'device_scale_factor must be a finite positive number'
    end

    private_class_method :dimensions, :scale_factor
  end
end
