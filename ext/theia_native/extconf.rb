# frozen_string_literal: true

require 'mkmf'
require 'rb_sys/mkmf'

# Source builds opt into Blitz through this Cargo feature. The Ruby driver checks
# whether the resulting extension exposes the renderer before using it.
create_rust_makefile('theia/theia_native') do |config|
  config.features = ['blitz'] if ENV['THEIA_BLITZ'] == '1'
end
