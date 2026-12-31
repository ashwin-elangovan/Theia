# Theia

Theia is a Ruby gem for capturing website screenshots, comparing images, and compressing images. It uses Ferrum for Chrome DevTools Protocol (CDP) capture and a native Rust extension for image processing. The image API accepts paths and binary strings and returns binary data you can save or pass to another operation.

## Install

```sh
gem install theia
```

Theia requires Ruby 3.2 or later. Precompiled gems target Ruby 3.2–3.4 on x86-64 and ARM64 Linux with glibc and on Intel and Apple Silicon macOS. Image comparison and compression run with the installed gem alone. CDP screenshots also need a browser binary or a WebSocket endpoint.

To build the source gem, install Rust 1.80.1 or later, a C/C++ toolchain, libclang, CMake, and NASM on x86-64. The build bundles the AVIF and WebP codecs. Optional Blitz builds require Rust 1.88 or later.

```sh
bundle install
bundle exec rake compile
bundle exec rspec
```

## Screenshots

```ruby
require 'theia'

Theia.configure do |config|
  config.screenshot_engine = :headless_shell
  config.browser_path = ENV.fetch('THEIA_BROWSER_PATH', nil)
  config.pool_size = 2
  config.timeout = 30
end

shot = Theia.screenshot(
  'https://example.com',
  device: :iphone_15_pro,
  full_page: true,
  format: :webp,
  wait_for_network_idle: true,
  wait_for_selector: '#app',
  ignore_selectors: ['.timestamp']
)
shot.save('screenshot.webp')
```

Theia reuses browser processes and opens a separate browser context for each capture. Use `Theia.shutdown!` to close the pool explicitly. A screenshot captures the viewport by default. Pass `element_selector:` for an element capture, or `full_page: true` for the document. An element selector takes precedence when both are supplied. Captures support custom `headers:`, `cookies:`, and PNG, JPEG, WebP, and AVIF output. The returned `ignored_regions` use coordinates in the captured image, including the device pixel ratio and crop offset.

For delayed content, use `wait: 1.5` to pause for 1.5 seconds after navigation and any network or selector waits. With `wait_for_images: true`, full-page captures scroll through the initial document once and restore the scroll position to trigger lazy loading. The browser requests eager loading and waits for the main document's image decoding attempts to finish, including failures. The defaults are `wait: 0` and `wait_for_images: false`. The CLI accepts `--wait 1.5 --wait-for-images`.

### Devices and viewports

| Device | CSS viewport | Pixel ratio | Mobile layout and touch |
| --- | --- | --- | --- |
| `:desktop` (default) | 1440 × 900 | 1 | No |
| `:desktop_hd` | 1920 × 1080 | 1 | No |
| `:mobile` | 390 × 844 | 3 | Yes |
| `:tablet` | 768 × 1024 | 2 | Yes |
| `:iphone` | 430 × 932 | 3 | Yes |
| `:android` | 360 × 800 | 3 | Yes |
| `:iphone_15_pro` | 393 × 852 | 3 | Yes |
| `:pixel_8` | 412 × 915 | 2.625 | Yes |
| `:ipad_pro` | 1024 × 1366 | 2 | Yes |

Override any preset with `viewport:` (positive integer width and height in CSS pixels), `device_scale_factor:` (a positive number), or `mobile:` (true or false). Theia applies the overrides before swapping width and height for `orientation: :landscape`. The desktop, mobile and tablet presets use the browser's own user agent. Platform and model presets set a user agent independently of the mobile flag.

```ruby
shot = Theia.screenshot(
  'https://example.com',
  viewport: { width: 430, height: 932 },
  device_scale_factor: 3,
  mobile: true
)
shot.save('mobile.png') # 1290 × 2796 pixels
```

The equivalent CLI command is `theia screenshot --viewport 430x932 --device-scale-factor 3 --mobile https://example.com mobile.png`. Use `--no-mobile` to turn off mobile emulation for a preset.

### Screenshot engines

| Engine | Source | Typical use |
| --- | --- | --- |
| `:headless_shell` | Finds `chrome-headless-shell` on PATH, then falls back to Chrome or Chromium | Default Chromium screenshots |
| `:chrome` | Chrome or Chromium in new headless mode | Chromium rendering |
| `:remote_cdp` | `ws_url:` or `THEIA_CDP_WS_URL` | A remote Chrome-compatible service |
| `:obscura` | A rendering-enabled Obscura executable or CDP URL | Lightweight browser rendering |
| `:lightpanda` | A Lightpanda executable or CDP URL | Viewport captures and layout checks |
| `:blitz` | Optional software renderer compiled into the gem | Static HTML such as emails and invoices |

Theia searches PATH for local browsers and accepts an explicit `browser_path`. Obscura and Lightpanda use their own renderers, so keep screenshot baselines tied to an engine. Lightpanda supports viewport capture. A remote provider's capabilities depend on the browser and CDP methods it exposes.

If DNS lookups dominate navigation, try `Theia.configure { |config| config.use_system_dns = true }`. This asks locally launched `:chrome` and `:headless_shell` browsers to use the system resolver by disabling Chromium's `AsyncDns` feature. The default is `false`. Benchmark both settings on your network. Theia pools browsers separately for different launch flags.

Install Blitz with `THEIA_BLITZ=1 gem install theia --platform ruby`, then capture static HTML using `Theia.screenshot(html: '<h1>Invoice</h1>', engine: :blitz)`. Blitz supports in-memory HTML and full-page output. Give it inline styles and assets. It renders static content without JavaScript, network waits, browser credentials, and selector options.

## Image comparison

```ruby
diff = Theia.compare(
  'baseline.png',
  shot.bytes,
  algorithm: :ssim,
  threshold: 0.98,
  mismatch_strategy: :pad,
  ignore_regions: shot.ignored_regions
)
diff.save_diff('diff.png')
puts diff.score
puts diff.passed?
```

| Algorithm | Threshold default | Result |
| --- | --- | --- |
| `:ssim` | `0.98` | Passes when mean structural similarity meets the threshold |
| `:ciede2000` | `2.3` | Passes when every included pixel is within the Delta E tolerance |
| `:pixel` | `0.1` | Passes when every included pixel is within the YIQ tolerance, with anti-aliasing ignored by default |
| `:phash` | `0.90` | Passes when perceptual-hash similarity meets the threshold. The result has no per-pixel mismatch count. |

Dimension mismatches raise by default. Use `:pad` to align both images to the top-left on transparent canvases or `:resize` to resize the second image to the first. Explicit mask rectangles use `{ x:, y:, width:, height: }`. A fully masked comparison passes with a score of `1.0`. Use `generate_diff: false` when you only need a score.

## Compression

```ruby
compressed = Theia.compress('photo.jpeg', format: :avif, quality: 75, target_size_kb: 100)
compressed.save('photo.avif')
puts compressed.savings_percent
```

Formats are `:png`, `:jpeg`, `:webp`, and `:avif`. Omitting `format:` keeps the source format. PNG encoding is lossless and accepts `compression_level: 0..9`. WebP also supports `lossless: true`. JPEG supports progressive encoding and composites transparency onto white. A size budget is in KiB and raises `Theia::CompressionError` if the encoder cannot meet it. PNG strips ancillary metadata according to oxipng's safe policy by default. With `strip_metadata: false`, PNG retains source PNG metadata and PNG/JPEG outputs can carry supported ICC and EXIF data. WebP and AVIF output are re-encoded without source metadata.

## Command line

```sh
theia screenshot --engine headless_shell --full-page https://example.com current.png
theia compare --algorithm ssim --diff diff.png baseline.png current.png
theia compress --format avif --quality 75 hero.png hero.avif
```

Use `theia COMMAND --help` for options. Screenshot and compression accept `-` as the output path to stream bytes to standard output. Comparison prints JSON and exits with status 0 for a pass, 1 for a difference, or 2 for an error.

## Migrating from the original gem

| Original call | Theia 2 equivalent |
| --- | --- |
| `Theia::Screenshot.new(url).to_png(path)` | `Theia.screenshot(url).save(path)` |
| `Theia::Screenshot.new(url).to_jpeg(path)` | `Theia.screenshot(url, format: :jpeg).save(path)` |
| `Theia::ImageCompare.new.compare(a, b, path)` | `Theia.compare(a, b, algorithm: :pixel).save_diff(path)` |
| `Theia::ImageCompress.new('jpg').compress(a, path)` | `Theia.compress(a, format: :jpeg).save(path)` |

Call `ComparisonResult#mismatched_pixels` to read the old comparison return value. Use `:pixel` for the nearest match to the original PNG threshold semantics. Regenerate screenshot baselines when switching engines or device presets.

## Development and benchmarks

```sh
cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
THEIA_TEST_BROWSER=/path/to/chromium bundle exec rspec
bundle exec rubocop
```

For full-page PNG timings, run `bundle exec ruby benchmark/screenshot.rb URL [URL ...]` with one or more page URLs. The script warms each browser and alternates the default and system DNS settings for local Chromium browsers. Set `THEIA_BROWSER_PATH` to test a different executable, or set `THEIA_ENGINE` to select a driver. Check reported heights for layout changes between captures.

To benchmark the release build on your machine, run `bundle exec rake compile` and time a fixed image pair. Reuse the same test images and options when comparing runs.

```sh
bundle exec ruby -Ilib -rtheia -rbenchmark/ips -e '
  input = File.binread("spec/fixtures/jpg_image.jpg")
  edited = Theia.compress(input, quality: 85).bytes
  Benchmark.ips do |bench|
    bench.report("SSIM") { Theia.compare(input, edited, generate_diff: false) }
    bench.report("pHash") { Theia.compare(input, edited, algorithm: :phash, generate_diff: false) }
  end
'
```

The release workflow builds the source gem and four platform gems with rake-compiler-dock. Configure a RubyGems trusted publisher for the release workflow and its `rubygems` environment before tagging a release.

Theia is licensed under the MIT License.
