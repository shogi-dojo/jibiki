#!/usr/bin/env ruby
# frozen_string_literal: true

# Selects unadded JMdict entries in BccwjBatch::JmdictSelector's learner
# priority order (priority tags, then Warodai coverage, then the rest), for
# when the BCCWJ pool (scripts/select_bccwj.rb) runs out. Writes the same
# candidate rows as select_bccwj.rb.

require 'json'
require 'optparse'
require 'sqlite3'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/jmdict_cache'
require_relative '../lib/jmdict_selector'
require_relative 'source_cli'

options = {
  source_url: BccwjBatch::DEFAULT_JMDICT_PATH,
  jmdict_cache: BccwjBatch::DEFAULT_JMDICT_CACHE,
  warodai_cache: BccwjBatch::DEFAULT_WARODAI_CACHE,
  entries_dir: 'entries',
  min_rank: 1,
  limit: 500,
  batch_size: 10,
  exclude: []
}

parser = OptionParser.new do |cli|
  cli.banner = 'Usage: select_jmdict.rb --output PATH [options]'
  cli.on('--source-url URL', "source_url recorded in candidate rows (default: #{options[:source_url]})") { |v| options[:source_url] = v }
  cli.on('--jmdict-cache PATH', "JMdict SQLite cache (default: #{options[:jmdict_cache]})") { |v| options[:jmdict_cache] = v }
  cli.on('--warodai-cache PATH', "Warodai SQLite cache (default: #{options[:warodai_cache]})") { |v| options[:warodai_cache] = v }
  cli.on('--entries-dir DIR', "Entries root to skip existing IDs (default: #{options[:entries_dir]})") { |v| options[:entries_dir] = v }
  cli.on('--min-rank N', String, 'Minimum rank in the JMdict order (inclusive, default: 1)') { |v| options[:min_rank] = Integer(v, 10) }
  cli.on('--max-rank N', String, 'Maximum rank in the JMdict order (inclusive)') { |v| options[:max_rank] = Integer(v, 10) }
  cli.on('--limit N', String, 'Maximum candidates to select (default: 500)') { |v| options[:limit] = Integer(v, 10) }
  cli.on('--batch-size N', String, 'Entries per dossier batch (default: 10)') { |v| options[:batch_size] = Integer(v, 10) }
  cli.on('--common [JMDICT]', "Only words with a JMdict priority tag that have no entry yet, numerals and names included; read from the archive (default: #{BccwjBatch::DEFAULT_JMDICT_PATH})") do |v|
    options[:pool] = :common
    options[:archive] = v || BccwjBatch::DEFAULT_JMDICT_PATH
  end
  cli.on('--narrow', 'Only narrow terms (lib/narrow_term.rb) that have no entry yet, for short entries') { options[:pool] = :narrow }
  cli.on('--exclude WORDS', 'Comma-separated lemmas to skip') { |v| options[:exclude].concat(v.split(',')) }
  cli.on('--output PATH', 'Write selected candidate JSON array to PATH') { |v| options[:output] = v }
  cli.on('--dossier-dir DIR', 'Optional directory to write batch dossier-NN.txt files') { |v| options[:dossier_dir] = v }
end
parser.parse!

unless options[:output]
  warn parser
  abort 'Provide --output PATH.'
end

SourceCLI.ensure_exists!(options[:jmdict_cache], options[:warodai_cache])

jmdict_db = SQLite3::Database.new(options[:jmdict_cache], readonly: true)
warodai_db = SQLite3::Database.new(options[:warodai_cache], readonly: true)

begin
  unless JmdictCache.current?(jmdict_db)
    abort "#{options[:jmdict_cache]} is out of date: rebuild it with scripts/build_jmdict_cache.rb"
  end
  # The cache records the archive's SHA-256 it was built from.
  source_sha256 = jmdict_db.get_first_value("SELECT value FROM meta WHERE key = 'sha256'")
  selector = BccwjBatch::JmdictSelector.new(
    jmdict_db:, warodai_db:, entries_dir: options[:entries_dir], min_rank: options[:min_rank],
    max_rank: options[:max_rank], limit: options[:limit], excluded_words: options[:exclude],
    pool: options.fetch(:pool, :priority), jmdict: options[:archive] && DictionarySources::Jmdict.new(options[:archive])
  )
  candidates = selector.select(source_url: options[:source_url], source_sha256:)
ensure
  jmdict_db.close
  warodai_db.close
end

SourceCLI.write_json(candidates, options[:output])

if options[:dossier_dir]
  BccwjBatch::DossierFormatter.write_batches(candidates, dir: options[:dossier_dir], batch_size: options[:batch_size])
end

if candidates.empty?
  warn 'Selected 0 candidates.'
else
  tiers = candidates.map { |c| c['source_tags'].delete_prefix('JMdict ') }.tally.map { |t, n| "#{n} #{t}" }
  puts "Selected #{candidates.size} candidates (ranks #{candidates.first['source_order']}.." \
       "#{candidates.last['source_order']}; #{tiers.join(', ')})"
end
