# frozen_string_literal: true

module Theia
  # Validates compression options and calculates output sizes.
  module ImageCompress
    module_function

    # A nil format preserves the detected input format. When provided,
    # target_size_kb limits output in 1,024-byte units and raises if it cannot be met.
    def call(input, format: nil, quality: 75, compression_level: 6, strip_metadata: true, progressive: true,
             lossless: false, target_size_kb: nil)
      validate!(format, quality, compression_level, target_size_kb)
      original = ImageInput.read(input)
      bytes, output_format = Native.compress(original, format&.to_sym, quality, compression_level, strip_metadata,
                                             progressive, lossless, target_size_kb)
      savings = original.bytesize - bytes.bytesize
      CompressionResult.new(bytes: bytes.freeze, format: output_format, original_size: original.bytesize,
                            compressed_size: bytes.bytesize, savings_bytes: savings,
                            savings_percent: savings.fdiv(original.bytesize) * 100)
    end

    def validate!(format, quality, compression_level, target_size_kb)
      if format && !%i[png jpg jpeg webp avif].include?(format.to_s.to_sym)
        raise UnsupportedFormatError, "Unsupported image format: #{format}"
      end
      unless quality.is_a?(Integer) && (1..100).cover?(quality)
        raise ConfigurationError,
              'quality must be an integer in 1..100'
      end

      unless compression_level.is_a?(Integer) && (0..9).cover?(compression_level)
        raise ConfigurationError, 'compression_level must be an integer in 0..9'
      end
      if target_size_kb.nil? || (target_size_kb.is_a?(Integer) && target_size_kb.positive? && target_size_kb < 2**64)
        return
      end

      raise ConfigurationError, 'target_size_kb must be a positive integer'
    end
  end
end
