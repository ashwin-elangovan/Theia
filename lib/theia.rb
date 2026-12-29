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
  def self.compress(input, **)
    ImageCompress.call(input, **)
  end

  def self.compare(left, right, **)
    ImageCompare.call(left, right, **)
  end

  def self.screenshot(url = nil, **)
    Screenshot.call(url, **)
  end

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
