# frozen_string_literal: true

require 'benchmark'
require 'theia'
require 'uri'

abort 'Usage: bundle exec ruby benchmark/screenshot.rb URL [URL ...]' if ARGV.empty?

engine = ENV.fetch('THEIA_ENGINE', 'chrome').to_sym
config = Theia.configuration
config.pool_size = 1
modes = %i[chrome headless_shell].include?(engine) ? [false, true] : [false]

# Start each browser before timing navigation. Theia creates a fresh context per capture.
modes.each do |enabled|
  config.use_system_dns = enabled
  Theia.screenshot(html: '<h1>Warm up</h1>', engine: engine, full_page: true)
end

puts "Engine #{engine} | median of 3 full-page PNG captures per setting"
ARGV.each_with_index do |url, index|
  samples = { false => [], true => [] }
  heights = []
  3.times do |round|
    order = (index + round).even? ? modes : modes.reverse
    order.each do |enabled|
      config.use_system_dns = enabled
      shot = nil
      samples[enabled] << Benchmark.realtime { shot = Theia.screenshot(url, engine: engine, full_page: true) }
      heights << shot.height
    end
  end

  timing = modes.map do |enabled|
    label = enabled ? 'system DNS' : 'default'
    format('%<label>s %<time>.3f s', label: label, time: samples.fetch(enabled).sort[1])
  end
  puts "#{URI(url).host} | #{timing.join(' | ')} | heights #{heights.uniq.join(', ')} px"
rescue Theia::Error => e
  warn "URL #{index + 1} failed (#{e.class})"
end
