# frozen_string_literal: true

require 'theia/version'
require 'theia/errors'
require 'theia/configuration'
require 'theia/results'
require 'theia/native'
require 'theia/image_input'
require 'theia/image_compress'
require 'theia/image_compare'
require 'theia/devices'
require 'theia/browser_pool'
require 'theia/drivers/base'
require 'theia/drivers/browser_process'
require 'theia/drivers/cdp'
require 'theia/drivers/blitz'
require 'theia/screenshot'

# Public entry points for screenshots, image comparison, and compression.
module Theia
  # Encode an image from a path or binary string. The result includes the encoded
  # bytes and the size difference from the original input.
  def self.compress(input, **)
    ImageCompress.call(input, **)
  end

  # Compare the baseline on the left with the candidate on the right. The selected
  # algorithm defines the threshold, and the result can include a PNG diff.
  def self.compare(left, right, **)
    ImageCompare.call(left, right, **)
  end

  # Capture a URL or inline HTML supplied as html:. The result bundles image bytes
  # with capture dimensions and any rectangles to ignore in a later comparison.
  def self.screenshot(url = nil, **)
    Screenshot.call(url, **)
  end

  # Close idle browsers and arrange for checked-out browsers to close on return.
  # A later capture can open a new pool.
  def self.shutdown!
    BrowserPool.shutdown
  end

  at_exit { shutdown! }

  def self.configuration
    @configuration ||= Configuration.new
  end

  def self.configure
    yield configuration
  end
end
