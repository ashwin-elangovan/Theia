# frozen_string_literal: true

require 'mkmf'
require 'rb_sys/mkmf'

create_rust_makefile('theia/theia_native') do |config|
  config.features = ['blitz'] if ENV['THEIA_BLITZ'] == '1'
end
