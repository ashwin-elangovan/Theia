# frozen_string_literal: true

module Theia
  class Error < StandardError; end
  class ConfigurationError < Error; end
  class UnsupportedEngineError < Error; end
  class UnsupportedCapabilityError < Error; end
  class BrowserError < Error; end
  class BrowserTimeoutError < BrowserError; end
  class ImageLoadError < Error; end
  class DimensionMismatchError < Error; end
  class UnsupportedFormatError < Error; end
  class CompressionError < Error; end
end
