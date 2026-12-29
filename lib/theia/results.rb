# frozen_string_literal: true

module Theia
  # Width, height, and ignored regions use pixels in the encoded bitmap. Pass
  # ignored_regions directly to Theia.compare when comparing this capture.
  ScreenshotResult = Data.define(:bytes, :format, :width, :height, :url, :engine, :ignored_regions) do
    def save(path)
      File.binwrite(path, bytes)
    end
  end

  # pHash reports a score for the image pair and leaves mismatched_pixels nil.
  # diff_bytes contains a PNG when the caller requests a diff.
  ComparisonResult = Data.define(:passed, :algorithm, :score, :mismatched_pixels, :total_pixels, :diff_bytes) do
    def passed?
      passed
    end

    def save_diff(path)
      raise Error, 'No diff image was generated' unless diff_bytes

      File.binwrite(path, diff_bytes)
    end
  end

  # Savings are relative to the source file or buffer size. Negative savings
  # mean the selected encoder and options produced a larger file.
  CompressionResult = Data.define(:bytes, :format, :original_size, :compressed_size, :savings_bytes,
                                  :savings_percent) do
    def save(path)
      File.binwrite(path, bytes)
    end
  end
end
