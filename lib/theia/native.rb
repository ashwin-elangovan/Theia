# frozen_string_literal: true

# Load the extension for this Ruby ABI.
module Theia
  ruby_abi = RUBY_VERSION.split('.').first(2).join('.')
  feature = "theia/#{ruby_abi}/theia_native"

  begin
    require feature
  rescue LoadError => e
    raise unless e.path == feature

    require 'theia/theia_native'
  end
end
