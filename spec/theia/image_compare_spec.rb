# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Theia, '.compare' do
  let(:png) { File.binread(File.expand_path('../fixtures/png_image.png', __dir__)) }
  let(:jpeg) { File.binread(File.expand_path('../fixtures/jpg_image.jpg', __dir__)) }

  it 'scores identical images at 1 and emits a valid PNG for each comparator' do
    %i[ssim ciede2000 pixel phash].each do |algorithm|
      result = described_class.compare(png, png, algorithm: algorithm)
      expect(result).to be_passed
      expect(result.score).to eq(1.0)
      expect(result.diff_bytes).to start_with("\x89PNG\r\n\x1a\n".b)
      expect(result.total_pixels).to eq(1024)
    end
  end

  it 'handles all dimension mismatch strategies' do
    expect { described_class.compare(png, jpeg) }.to raise_error(Theia::DimensionMismatchError)
    expect(described_class.compare(png, jpeg, mismatch_strategy: :pad).total_pixels).to eq(389 * 410)
    expect(described_class.compare(png, jpeg, mismatch_strategy: :resize).total_pixels).to eq(1024)
  end

  it 'excludes masked pixels and can skip producing a diff' do
    result = described_class.compare(png, jpeg, mismatch_strategy: :resize, generate_diff: false,
                                                ignore_regions: [{ x: -4, y: 0, width: 36, height: 32 }])
    expect(result).to be_passed
    expect(result).to have_attributes(score: 1.0, total_pixels: 0, mismatched_pixels: 0, diff_bytes: nil)
  end

  it 'distinguishes perceptual similarity from strict pixel equality' do
    compressed = described_class.compress(jpeg, quality: 85)
    expect(described_class.compare(jpeg, compressed.bytes, algorithm: :ssim, threshold: 0.90)).to be_passed
    expect(described_class.compare(jpeg, compressed.bytes, algorithm: :pixel, threshold: 0)).not_to be_passed
    expect(described_class.compare(jpeg, compressed.bytes, algorithm: :phash).mismatched_pixels).to be_nil
  end
end
