# frozen_string_literal: true

# Load the extension for this Ruby ABI.
module Theia
  # Platform gems can package a binary per Ruby minor version. The local build
  # also supports the shared load path used by the source gem.
  ruby_abi = RUBY_VERSION.split('.').first(2).join('.')
  feature = "theia/#{ruby_abi}/theia_native"

  begin
    require feature
  rescue LoadError => e
    # Fall back only when the specific versioned file is missing. Surface errors
    # raised inside an extension so loading failures remain diagnosable.
    raise unless e.path == feature

    require 'theia/theia_native'
  end
end
