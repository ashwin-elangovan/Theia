# frozen_string_literal: true

module Theia
  ScreenshotResult = Data.define(:bytes, :format, :width, :height, :url, :engine, :ignored_regions) do
    def save(path)
      File.binwrite(path, bytes)
    end
  end

  ComparisonResult = Data.define(:passed, :algorithm, :score, :mismatched_pixels, :total_pixels, :diff_bytes) do
    def passed?
      passed
    end

    def save_diff(path)
      raise Error, 'No diff image was generated' unless diff_bytes

      File.binwrite(path, diff_bytes)
    end
  end

  CompressionResult = Data.define(:bytes, :format, :original_size, :compressed_size, :savings_bytes,
                                  :savings_percent) do
    def save(path)
      File.binwrite(path, bytes)
    end
  end
end
