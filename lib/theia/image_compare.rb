# frozen_string_literal: true

module Theia
  # Validates comparison inputs and maps native results to the Ruby API.
  module ImageCompare
    # SSIM and pHash need a minimum similarity score. Pixel uses a normalized
    # maximum difference, and CIEDE2000 uses a maximum difference in Delta E units.
    DEFAULT_THRESHOLDS = { ssim: 0.98, ciede2000: 2.3, pixel: 0.1, phash: 0.90 }.freeze
    RECTANGLE_KEYS = %i[x y width height].freeze

    module_function

    def call(left, right, algorithm: :ssim, threshold: nil, mismatch_strategy: :fail, ignore_regions: [],
             generate_diff: true, diff_color: [255, 0, 128], include_aa: false)
      algorithm = algorithm.to_s.to_sym
      threshold = validate_threshold(algorithm, threshold)
      strategy = mismatch_strategy.to_s.to_sym
      raise ConfigurationError, "Unknown mismatch strategy: #{strategy}" unless %i[fail pad resize].include?(strategy)

      options = [generate_diff, include_aa, validate_color(diff_color)]
      passed, score, mismatches, total, diff = Native.compare(
        ImageInput.read(left), ImageInput.read(right), algorithm, threshold, strategy,
        rectangles(ignore_regions), options
      )
      ComparisonResult.new(passed: passed, algorithm: algorithm, score: score, mismatched_pixels: mismatches,
                           total_pixels: total, diff_bytes: diff&.freeze)
    end

    def validate_threshold(algorithm, threshold)
      default = DEFAULT_THRESHOLDS.fetch(algorithm) { raise ConfigurationError, "Unknown algorithm: #{algorithm}" }
      return default if threshold.nil?

      number = Float(threshold)
      return number if number.finite? && number >= 0 && (algorithm == :ciede2000 || number <= 1)

      raise ConfigurationError, "Threshold out of range for #{algorithm}"
    rescue ArgumentError, TypeError
      raise ConfigurationError, 'Threshold must be a number'
    end

    def validate_color(color)
      if color.is_a?(Array) && color.length == 3 && color.all? do |channel|
        channel.is_a?(Integer) && (0..255).cover?(channel)
      end
        return color
      end

      raise ConfigurationError, 'diff_color must contain three integers in 0..255'
    end

    # Origins may lie outside the image, for instance after clipping a screenshot.
    # Rust clips the rectangles to the dimensions of the comparison grid.
    def rectangles(regions)
      raise ConfigurationError, 'ignore_regions must be an array of rectangles' unless regions.is_a?(Array)

      regions.map do |rect|
        values = rect.values_at(*RECTANGLE_KEYS) if rect.is_a?(Hash)
        unless values&.all? { |value| value.is_a?(Integer) && (-(2**63)...(2**63)).cover?(value) } &&
               values[2] >= 0 && values[3] >= 0
          raise ConfigurationError, 'Regions require integer x, y, width and height with nonnegative sizes'
        end

        values
      end
    end
  end
end
