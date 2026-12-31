# frozen_string_literal: true

require 'spec_helper'
require 'webrick'

RSpec.describe Theia, '.screenshot' do
  let(:html) { File.read(File.expand_path('../fixtures/capture.html', __dir__)) }

  context 'with a local Chrome or Chromium' do
    let(:server) do
      WEBrick::HTTPServer.new(
        BindAddress: '127.0.0.1', Port: 0, AccessLog: [], Logger: WEBrick::Log.new(File::NULL)
      )
    end
    let(:url) { "http://127.0.0.1:#{server.config[:Port]}/" }

    around do |example|
      browser = ENV.fetch('THEIA_TEST_BROWSER', nil)
      skip 'Set THEIA_TEST_BROWSER to run the Chrome integration specs' unless browser

      previous = described_class.configuration.dup
      described_class.configure do |config|
        config.browser_path = browser
        config.browser_options = ENV['THEIA_TEST_NO_SANDBOX'] == '1' ? { 'no-sandbox' => nil } : {}
        config.timeout = 10
        config.pool_size = 1
      end

      fixture = html
      server.mount_proc('/') do |request, response|
        response['Content-Type'] = 'text/html'
        response.body = fixture.sub('TOKEN', request.query['color'] == 'blue' ? 'blue' : 'red')
      end
      thread = Thread.new { server.start }
      example.run
    ensure
      if previous
        described_class.shutdown!
        server.shutdown
        thread&.join
        described_class.configure do |config|
          %i[browser_path browser_options timeout pool_size use_system_dns].each do |attribute|
            config.public_send("#{attribute}=", previous.public_send(attribute))
          end
        end
      end
    end

    it 'uses a separate browser for system DNS and preserves existing launch options' do
      allow(Ferrum::Browser).to receive(:new).and_call_original
      config = described_class.configuration
      flags = config.browser_options.merge('disable-features' => 'TranslateUI').freeze
      config.browser_options = flags
      [false, true, false].each do |enabled|
        config.use_system_dns = enabled
        described_class.screenshot(html: html, engine: :chrome)
      end

      expect(Ferrum::Browser).to have_received(:new).with(hash_including(browser_options: flags)).once
      expected = flags.merge('disable-features' => 'TranslateUI,AsyncDns')
      expect(Ferrum::Browser).to have_received(:new).with(hash_including(browser_options: expected)).once
    end

    it 'masks a changing page region so the screenshots compare exactly' do
      options = { full_page: true, wait_for_network_idle: true, wait_for_selector: '.timestamp',
                  ignore_selectors: ['.timestamp'] }
      first = described_class.screenshot(url, **options)
      second = described_class.screenshot("#{url}?color=blue", **options)
      expect(first).to have_attributes(width: 1440, height: 1200)
      expect(first.ignored_regions).to eq([{ x: 12, y: 20, width: 80, height: 20 }])
      expect(described_class.compare(first.bytes, second.bytes).score).to be < 1.0
      result = described_class.compare(first.bytes, second.bytes, ignore_regions: first.ignored_regions, threshold: 1.0)
      expect(result).to have_attributes(passed: true, score: 1.0)
    end

    it 'captures a below-the-fold element and transcodes it to WebP' do
      shot = described_class.screenshot(html: html, engine: :chrome, element_selector: '#stable', format: :webp)
      expect(shot).to have_attributes(width: 100, height: 40, format: :webp, url: nil)
      expect(shot.bytes).to start_with('RIFF')
    end

    it 'applies a custom mobile viewport, touch input and scaling to the capture and masks' do
      page = <<~HTML
        <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
        <body style="margin:0"><div style="height:10px"></div>
        <script>
          if (navigator.maxTouchPoints > 0 && innerWidth === 430) document.querySelector('div').id = 'touch';
        </script>
      HTML
      shot = described_class.screenshot(html: page, viewport: { width: 430, height: 932 }, mobile: true,
                                        device_scale_factor: 3, ignore_selectors: ['#touch'])
      expect(shot).to have_attributes(width: 1290, height: 2796)
      expect(shot.ignored_regions).to eq([{ x: 0, y: 0, width: 1290, height: 30 }])
    end

    it 'uses custom landscape width and the document height for full-page capture' do
      shot = described_class.screenshot(html: html, device: :tablet, orientation: :landscape,
                                        viewport: { width: 400, height: 800 }, full_page: true)
      expect(shot).to have_attributes(width: 1600, height: 2400)
    end

    it 'scrolls to delayed lazy images and measures the page after they load' do
      page = <<~HTML
        <!doctype html><body style="margin:0; height:3600px">
        <img id="photo" loading="lazy" style="position:absolute; top:3000px; width:100px; height:100px">
        <script>
          const image = document.getElementById('photo');
          image.onload = () => document.body.style.height = '3700px';
          setTimeout(() => new IntersectionObserver(([entry]) => {
            if (entry.isIntersecting) image.src = 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==';
          }).observe(image), 100);
        </script>
      HTML
      shot = described_class.screenshot(html: page, full_page: true, wait: 0.2, wait_for_images: true)
      expect(shot.height).to eq(3700)
    end

    it 'connects to a separately launched browser through a WebSocket endpoint' do
      options = described_class.configuration.browser_options
      browser = Ferrum::Browser.new(browser_path: described_class.configuration.browser_path, headless: :new,
                                    browser_options: options)
      shot = described_class.screenshot(url, engine: :remote_cdp, ws_url: browser.process.ws_url.to_s)
      expect(shot).to have_attributes(engine: :remote_cdp, width: 1440, height: 900)
    ensure
      described_class.shutdown!
      browser&.quit
    end
  end

  it 'validates incompatible Lightpanda captures before opening a connection' do
    expect { described_class.screenshot(html: html, engine: :lightpanda, full_page: true) }
      .to raise_error(Theia::UnsupportedCapabilityError)
  end

  it 'rejects negative delays before opening a browser' do
    expect { described_class.screenshot(html: html, wait: -1) }.to raise_error(Theia::ConfigurationError, /wait/)
  end

  it 'renders HTML without a browser when the optional Blitz feature is enabled' do
    if Theia::Native.respond_to?(:render_html)
      result = described_class.screenshot(html: html, engine: :blitz, full_page: true)
      expect(result).to have_attributes(width: 1440, height: 1200, engine: :blitz)
      expect(result.bytes).to start_with("\x89PNG\r\n\x1a\n".b)
    else
      expect do
        described_class.screenshot(html: html, engine: :blitz)
      end.to raise_error(Theia::UnsupportedEngineError, /THEIA_BLITZ/)
    end
  end
end
