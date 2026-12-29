# frozen_string_literal: true

module Theia
  # Viewport, pixel ratio, and user agent presets.
  module Devices
    # Dimensions use CSS pixels. A device pixel ratio of 2 maps each CSS pixel
    # to two bitmap pixels along each axis.
    Device = Data.define(:width, :height, :dpr, :mobile, :user_agent)
    IOS_AGENT = 'Mozilla/5.0 (%s; CPU %s OS 17_0 like Mac OS X) AppleWebKit/605.1.15 ' \
                '(KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'
    ANDROID_AGENT = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) ' \
                    'Chrome/131.0.0.0 Mobile Safari/537.36'
    PRESETS = {
      desktop: Device.new(1440, 900, 1.0, false, nil),
      desktop_hd: Device.new(1920, 1080, 1.0, false, nil),
      iphone_15_pro: Device.new(393, 852, 3.0, true, format(IOS_AGENT, 'iPhone', 'iPhone').freeze),
      pixel_8: Device.new(412, 915, 2.625, true, ANDROID_AGENT),
      ipad_pro: Device.new(1024, 1366, 2.0, true, format(IOS_AGENT, 'iPad', 'iPhone').freeze)
    }.freeze

    def self.fetch(name, orientation)
      device = PRESETS.fetch(name.to_s.to_sym) { raise ConfigurationError, "Unknown device: #{name}" }
      case orientation.to_s
      when 'portrait' then device
      when 'landscape' then device.with(width: device.height, height: device.width)
      else raise ConfigurationError, "Unknown orientation: #{orientation}"
      end
    end
  end
end
