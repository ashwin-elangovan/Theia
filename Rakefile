# frozen_string_literal: true

require 'rake/clean'
require 'rb_sys/extensiontask'
require 'rspec/core/rake_task'
require 'rubocop/rake_task'

RbSys::ExtensionTask.new('theia_native', Gem::Specification.load('theia.gemspec')) do |extension|
  extension.lib_dir = 'lib/theia'
end

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new
task default: %i[compile spec]
