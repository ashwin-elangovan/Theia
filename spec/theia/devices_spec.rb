# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Theia::Devices do
  describe '.fetch' do
    it 'provides touch presets with browser or platform user agents' do
      expect(described_class.fetch(:mobile, :portrait)).to have_attributes(width: 390, height: 844, mobile: true)
      expect(described_class.fetch(:tablet, :portrait)).to have_attributes(width: 768, height: 1024, mobile: true)
      expect(described_class.fetch(:iphone, :portrait).user_agent).to include('iPhone')
      expect(described_class.fetch(:android, :portrait).user_agent).to include('Android')
    end

    it 'applies overrides before rotation and keeps the original preset intact' do
      viewport = { 'width' => 320, 'height' => 640 }.freeze
      device = described_class.fetch(
        'iphone_15_pro', 'landscape', viewport: viewport, device_scale_factor: 1.25, mobile: false
      )
      expect(device).to have_attributes(width: 640, height: 320, dpr: 1.25, mobile: false)
      expect(described_class.fetch(:iphone_15_pro, :portrait))
        .to have_attributes(width: 393, height: 852, dpr: 3.0, mobile: true)
    end

    [
      { viewport: '430x932' }, { viewport: { width: 430 } }, { viewport: { width: 0, height: 932 } },
      { viewport: { width: 430, height: 1.5 } }, { device_scale_factor: 0 }, { device_scale_factor: Float::INFINITY },
      { device_scale_factor: '2' }, { mobile: 'false' }
    ].each do |options|
      it "rejects #{options.inspect}" do
        expect { described_class.fetch(:desktop, :portrait, **options) }.to raise_error(Theia::ConfigurationError)
      end
    end
  end
end
