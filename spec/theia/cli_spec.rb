# frozen_string_literal: true

require 'spec_helper'
require 'stringio'
require 'theia/cli'

RSpec.describe Theia::CLI do
  subject(:cli) { described_class.new(stdin: stdin, stdout: stdout, stderr: stderr) }

  let(:stdout) { StringIO.new }
  let(:stderr) { StringIO.new }
  let(:png) { File.expand_path('../fixtures/png_image.png', __dir__) }
  let(:stdin) { StringIO.new(File.binread(png)) }

  it 'reads binary input and writes binary output through standard streams' do
    expect(cli.run(%w[compress --format webp - -])).to eq(0)
    expect(stdout.string).to start_with('RIFF')
  end

  it 'reports a passing comparison in JSON' do
    expect(cli.run(['compare', png, png])).to eq(0)
    expect(JSON.parse(stdout.string)).to include('passed' => true, 'score' => 1.0)
  end

  it 'reports an invalid option as a CLI error' do
    expect(cli.run(%w[compress --unknown])).to eq(2)
    expect(stderr.string).to include('invalid option')
  end

  it 'passes custom device options to the screenshot API' do
    allow(Theia).to receive(:screenshot).and_return(instance_double(Theia::ScreenshotResult, bytes: 'image'))
    args = %w[screenshot --device tablet --viewport 320x720 --device-scale-factor 1.5 --no-mobile https://example.com -]
    expect(cli.run(args)).to eq(0)
    expect(Theia).to have_received(:screenshot).with(
      'https://example.com', device: 'tablet', mobile: false, viewport: { width: 320, height: 720 },
                             device_scale_factor: 1.5
    )
  end
end
