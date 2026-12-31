# frozen_string_literal: true

require 'json'
require 'optparse'
require 'theia'

module Theia
  # Command-line adapter for the public Theia API.
  class CLI
    COMMANDS = %w[screenshot compare compress].freeze

    def initialize(stdin: $stdin, stdout: $stdout, stderr: $stderr)
      @stdin = stdin
      @stdout = stdout
      @stderr = stderr
    end

    # Return a process status. Zero means success, 1 means compare found a
    # difference, and 2 means the command could not run successfully.
    def run(arguments)
      args = arguments.dup
      case (command = args.shift)
      when nil, '--help', '-h' then @stdout.puts('Usage: theia {screenshot|compare|compress} [options]')
      when '--version', '-v' then @stdout.puts(Theia::VERSION)
      when *COMMANDS then return public_send(command, args)
      else raise OptionParser::InvalidArgument, "unknown command #{command}"
      end
      0
    rescue Theia::Error, OptionParser::ParseError, SystemCallError => e
      @stderr.puts("theia: #{e.message}")
      2
    end

    def screenshot(args)
      options = {}
      parser = OptionParser.new do |p|
        p.banner = 'Usage: theia screenshot [options] URL OUTPUT'
        p.on('--html FILE', 'Capture a local HTML file; use - for standard input') { |v| options[:html_path] = v }
        p.on('--engine ENGINE') { |v| options[:engine] = v }
        p.on('--ws-url URL') { |v| options[:ws_url] = v }
        device_options(p, options)
        p.on('--full-page') { options[:full_page] = true }
        p.on('--element SELECTOR') { |v| options[:element_selector] = v }
        p.on('--wait SECONDS', Float) { |v| options[:wait] = v }
        p.on('--wait-for-images') { options[:wait_for_images] = true }
        p.on('--wait-for SELECTOR') { |v| options[:wait_for_selector] = v }
        p.on('--wait-for-network-idle') { options[:wait_for_network_idle] = true }
        p.on('--[no-]freeze-animations') { |v| options[:freeze_animations] = v }
        format_options(p, options)
      end
      return 0 if parse_help(parser, args)

      path = options.delete(:html_path)
      positionals(args, path ? 1 : 2, parser)
      options[:html] = read_html(path) if path
      url = args.shift unless path
      write(args.first, Theia.screenshot(url, **options).bytes)
      0
    end

    def compare(args)
      # Generate a diff image only when there is a destination for the binary output.
      options = { generate_diff: false }
      diff_path = nil
      parser = OptionParser.new do |p|
        p.banner = 'Usage: theia compare [options] BASELINE CURRENT'
        p.on('--algorithm ALGORITHM') { |v| options[:algorithm] = v }
        p.on('--threshold NUMBER', Float) { |v| options[:threshold] = v }
        p.on('--mismatch-strategy STRATEGY') { |v| options[:mismatch_strategy] = v }
        p.on('--include-aa') { options[:include_aa] = true }
        p.on('--diff FILE') do |v|
          diff_path = v
          options[:generate_diff] = true
        end
      end
      return 0 if parse_help(parser, args)

      positionals(args, 2, parser)
      result = Theia.compare(*args.map { |path| read_image(path) }, **options)
      result.save_diff(diff_path) if diff_path
      @stdout.puts(JSON.generate(result.to_h.except(:diff_bytes)))
      result.passed? ? 0 : 1
    end

    def compress(args)
      options = {}
      parser = OptionParser.new do |p|
        p.banner = 'Usage: theia compress [options] INPUT OUTPUT'
        format_options(p, options)
        p.on('--compression-level NUMBER', Integer) { |v| options[:compression_level] = v }
        p.on('--target-size-kb NUMBER', Integer) { |v| options[:target_size_kb] = v }
        p.on('--[no-]strip-metadata') { |v| options[:strip_metadata] = v }
        p.on('--[no-]progressive') { |v| options[:progressive] = v }
        p.on('--lossless') { options[:lossless] = true }
      end
      return 0 if parse_help(parser, args)

      positionals(args, 2, parser)
      write(args.last, Theia.compress(read_image(args.first), **options).bytes)
      0
    end

    private

    def device_options(parser, options)
      parser.on('--device DEVICE', Devices::PRESETS.keys.join(', ')) { |v| options[:device] = v }
      parser.on('--orientation ORIENTATION') { |v| options[:orientation] = v }
      parser.on('--viewport WIDTHxHEIGHT', /\A(\d+)x(\d+)\z/i) do |_, width, height|
        options[:viewport] = { width: width.to_i, height: height.to_i }
      end
      parser.on('--device-scale-factor NUMBER', Float) { |v| options[:device_scale_factor] = v }
      parser.on('--[no-]mobile') { |v| options[:mobile] = v }
    end

    def format_options(parser, options)
      parser.on('--format FORMAT') { |v| options[:format] = v }
      parser.on('--quality NUMBER', Integer) { |v| options[:quality] = v }
    end

    def parse_help(parser, args)
      help = false
      parser.on('--help', '-h') { help = true }
      parser.parse!(args)
      @stdout.puts(parser) if help
      help
    end

    def positionals(args, count, parser)
      return if args.size == count

      raise OptionParser::MissingArgument, parser.banner
    end

    def read_html(path)
      return @stdin.read if path == '-'

      File.read(path, encoding: 'UTF-8')
    end

    def read_image(path)
      return path unless path == '-'

      @stdin.binmode
      @stdin.read
    end

    def write(path, bytes)
      if path == '-'
        @stdout.binmode
        @stdout.write(bytes)
      else
        File.binwrite(path, bytes)
      end
    end
  end
end
