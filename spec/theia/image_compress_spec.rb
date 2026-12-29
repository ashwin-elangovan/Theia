# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'

RSpec.describe Theia, '.compress' do
  let(:png) { File.expand_path('../fixtures/png_image.png', __dir__) }
  let(:jpeg) { File.expand_path('../fixtures/jpg_image.jpg', __dir__) }

  it 'round-trips every supported format through the in-memory API' do
    %i[png jpeg webp avif].each do |format|
      encoded = described_class.compress(png, format: format)
      decoded = described_class.compress(encoded.bytes, format: :png)
      expect(encoded).to have_attributes(format: format, compressed_size: encoded.bytes.bytesize)
      expect(decoded.bytes).to start_with("\x89PNG\r\n\x1a\n".b)
    end
  end

  it 'keeps the original format by default and can save binary output' do
    result = described_class.compress(jpeg)
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'copy.jpeg')
      result.save(path)
      expect(File.binread(path)).to eq(result.bytes)
    end
    expect(result.format).to eq(:jpeg)
  end

  it 'fits a target budget, and reports an impossible budget' do
    expect(described_class.compress(jpeg, format: :webp, target_size_kb: 12).bytes.bytesize).to be <= 12 * 1024
    expect { described_class.compress(jpeg, format: :jpeg, target_size_kb: 1) }.to raise_error(Theia::CompressionError)
  end

  it 'reports invalid input and unsupported output formats' do
    expect { described_class.compress('garbage'.b) }.to raise_error(Theia::ImageLoadError)
    expect { described_class.compress(png, format: :gif) }.to raise_error(Theia::UnsupportedFormatError)
  end
end
