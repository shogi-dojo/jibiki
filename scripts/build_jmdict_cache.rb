#!/usr/bin/env ruby
# frozen_string_literal: true

# Builds the SQLite copy of JMdict that select_bccwj.rb and select_jmdict.rb
# read (lib/jmdict_cache.rb). Takes a few minutes; run it after a JMdict
# update or when a selector says the cache is out of date.
#
#   LANG=en_US.UTF-8 bundle exec ruby scripts/build_jmdict_cache.rb [--output tmp/jmdict_cache.sqlite]

require 'etc'
require 'optparse'
require_relative '../lib/bccwj_batch'
require_relative '../lib/jmdict_cache'
require_relative 'source_cli'

output = BccwjBatch::DEFAULT_JMDICT_CACHE
OptionParser.new do |cli|
  cli.banner = 'Usage: build_jmdict_cache.rb [--output PATH]'
  cli.on('--output PATH', "Cache to write (default: #{output})") { |v| output = v }
end.parse!

SourceCLI.ensure_exists!(SourceCLI::JMDICT_PATH)
workers = (Etc.nprocessors - 3).clamp(1, 7) # leave the machine usable
puts "#{JmdictCache.build(path: output, archive: SourceCLI::JMDICT_PATH, workers:)} entries in #{output}"
