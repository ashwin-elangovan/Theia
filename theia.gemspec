# frozen_string_literal: true

require_relative 'lib/theia/version'

Gem::Specification.new do |spec|
  spec.name = 'theia'
  spec.version = Theia::VERSION
  spec.authors = ['Ashwin Elangovan']
  spec.email = ['ashelangovan97@gmail.com']
  spec.homepage = 'http://github.com/ashelangovan/theia'
  spec.license = 'MIT'
  spec.summary = 'Capture website screenshots, compare images, and compress images'
  spec.required_ruby_version = '>= 3.2'
  spec.require_paths = ['lib']
  spec.extensions = ['ext/theia_native/extconf.rb']
  spec.files = Dir['lib/**/*.rb', 'ext/**/*.{rb,rs,toml}', 'exe/*', 'Cargo.{toml,lock}', 'LICENSE', 'README.md']
  spec.bindir = 'exe'
  spec.executables = spec.files.grep(%r{\Aexe/}).map { |file| File.basename(file) }

  spec.add_dependency 'ferrum', '~> 0.15.0'
  spec.add_dependency 'rb_sys', '~> 0.9'

  spec.add_development_dependency 'benchmark-ips', '~> 2.0'
  spec.add_development_dependency 'rake', '~> 13.0'
  spec.add_development_dependency 'rake-compiler', '~> 1.2'
  spec.add_development_dependency 'rake-compiler-dock', '~> 1.0'
  spec.add_development_dependency 'rspec', '~> 3.13'
  spec.add_development_dependency 'rubocop', '~> 1.0'
  spec.add_development_dependency 'rubocop-rspec', '~> 3.0'
  spec.add_development_dependency 'webrick', '~> 1.8'
  spec.add_development_dependency 'yard', '~> 0.9'
  spec.metadata['rubygems_mfa_required'] = 'true'
end
