#!/usr/bin/env ruby
# frozen_string_literal: true

# Cuts the JMdict words without an entry into rank ranges for author_cycle.rb
# --ranks, one per agent:
#
#   ruby scripts/plan_ranges.rb --count 4 --words 500
#
# Ranges never overlap and leave no gap. Ranks depend on the JMdict and Warodai
# caches scripts/setup_sources.rb builds: rerun it first, and plan again when a
# cache changes.

require 'optparse'
require 'sqlite3'
require_relative '../lib/jmdict_cache'
require_relative '../lib/jmdict_selector'
require_relative 'source_cli'

options = { count: 4, words: 500, after: 0, jmdict_cache: BccwjBatch::DEFAULT_JMDICT_CACHE, warodai_cache: BccwjBatch::DEFAULT_WARODAI_CACHE }
OptionParser.new do |cli|
  cli.banner = 'Usage: plan_ranges.rb [--count N] [--words N] [--after RANK]'
  cli.on('--count N', Integer, "Ranges to cut (default: #{options[:count]})") { |v| options[:count] = v }
  cli.on('--words N', Integer, "Unadded words per range (default: #{options[:words]})") { |v| options[:words] = v }
  cli.on('--after RANK', Integer, 'Start after this rank (default: 0); pass the end of the last range ' \
                                  'handed out while any is unmerged') { |v| options[:after] = v }
  cli.on('--jmdict-cache PATH', 'JMdict SQLite cache') { |v| options[:jmdict_cache] = v }
  cli.on('--warodai-cache PATH', 'Warodai SQLite cache') { |v| options[:warodai_cache] = v }
end.parse!
abort '--count and --words must be positive.' unless options[:count].positive? && options[:words].positive?

SourceCLI.ensure_exists!(options[:jmdict_cache], options[:warodai_cache])
jmdict_db = SQLite3::Database.new(options[:jmdict_cache], readonly: true)
unless JmdictCache.current?(jmdict_db)
  abort "#{options[:jmdict_cache]} is out of date: run scripts/setup_sources.rb"
end
after = options[:after]
words = BccwjBatch::JmdictSelector.new(
  jmdict_db:,
  warodai_db: SQLite3::Database.new(options[:warodai_cache], readonly: true),
  min_rank: after + 1, limit: options[:count] * options[:words]
).select(source_url: nil, source_sha256: nil)
abort 'No unadded words after that rank.' if words.empty?

puts "ranks\twords\tfirst\tlast"
words.each_slice(options[:words]) do |slice|
  last = slice.last['source_order']
  puts ["#{after + 1}-#{last}", slice.size, slice.first['written'], slice.last['written']].join("\t")
  after = last
end
