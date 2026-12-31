# frozen_string_literal: true

module Theia
  module Drivers
    # Shared request and capture contracts for screenshot drivers.
    class Base
      # regions and origin_x/origin_y share CSS document coordinates. The caller
      # uses dpr (device pixel ratio) to translate them to bitmap coordinates.
      Capture = Data.define(:bytes, :url, :regions, :origin_x, :origin_y, :dpr)
      Request = Data.define(
        :url, :html, :device, :orientation, :full_page, :format, :quality, :freeze_animations,
        :wait_for_network_idle, :wait_for_selector, :wait, :wait_for_images,
        :element_selector, :ignore_selectors, :headers, :cookies
      )

      def initialize(engine:)
        @engine = engine
      end

      def capabilities
        self.class::CAPABILITIES.fetch(@engine)
      end

      private

      def check_capability!(name, requested)
        return unless requested && !capabilities.fetch(name)

        raise UnsupportedCapabilityError, "#{@engine} does not support #{name.to_s.delete_prefix('supports_')}"
      end
    end
  end
end
