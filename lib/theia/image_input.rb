# frozen_string_literal: true

module Theia
  # Accepts image bytes or reads the file at the given path.
  module ImageInput
    module_function

    def read(input)
      return read_file(input.to_path) if input.respond_to?(:to_path)
      raise ImageLoadError, 'Expected a file path or binary String' unless input.is_a?(String)

      # A String can represent a path or an image. Preserve image bytes with NULs
      # or invalid text encoding, and allow a binary-encoded filename when it exists.
      return input if input.include?("\0") || !input.valid_encoding?
      return input if input.encoding == Encoding::BINARY && !file?(input)

      read_file(input)
    end

    def read_file(path)
      File.binread(path)
    rescue SystemCallError, ArgumentError => e
      raise ImageLoadError, e.message
    end

    def file?(path)
      File.file?(path)
    rescue SystemCallError, ArgumentError
      false
    end
  end
end
