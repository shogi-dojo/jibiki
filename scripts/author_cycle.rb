#!/usr/bin/env ruby
# frozen_string_literal: true

# The whole word-addition loop without an agent in it: select → author each
# batch through one headless model call (Authoring::BatchAuthor, retries only
# for failing words) → render → jb check → one commit per word → checkpoint
# ledgers → Kanjium accents. Resumable: rerun the same command after a stop.
#
#   ruby scripts/author_cycle.rb --tag n10k-500ab --next 500
#
# --next N selects N words from the highest BCCWJ rank the ledgers record on;
# --min-rank/--limit pick the range by hand. --source jmdict selects from the
# whole of JMdict in learner priority order instead (scripts/select_jmdict.rb),
# for when the BCCWJ pool runs out; --next then takes the first N without an
# entry. --source common selects the words with a JMdict
# priority tag that entries/ still lacks; it always starts from the commonest.
# --ranks FROM-TO takes exactly the unadded JMdict words in that rank range
# (scripts/plan_ranges.rb cuts them), so several cycles can run at once: the
# work directory and the ledgers are named after the range, and PROGRESS.md is
# left alone.
#
# --source narrow selects narrow terms and names and writes them as short
# entries, without an example.
#
# The model defaults to Gemini 4 Hydrogen (high) through Antigravity; pick
# another with --provider/--model (scripts/acp_models.rb lists them).
#
# Everything lives in tmp/<tag>/: sources.json, batch-NN.json payloads, the
# prompt and reply of every call, usage.tsv (one row per call),
# reading-flags.jsonl (analyzer disagreements to review) and state.json.
#
# --offline calls no model: it writes the prompts that have no saved reply yet
# and stops, for an agent to answer them (docs/adding-words.md).
#
# DEFAULT_AUTHOR_ID in each entry is the provider, also under --replay: name
# the one that wrote the replies.
#
# Each word gets 3 graded examples until entries/ holds 70,000 entries, then
# 1 (a core entry; Authoring::ExamplePolicy), decided per batch, so a cycle may
# cross the line. --examples overrides that for the whole cycle. state.json
# keeps the starting entry count or the override, so a rerun decides the same.

require 'date'
require 'fileutils'
require 'json'
require 'optparse'
require 'rbconfig'
require_relative '../lib/acp_client'
require_relative '../lib/bccwj_batch'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/authoring/batch_author'
require_relative '../lib/authoring/example_policy'
require_relative '../lib/authoring/ordered_pool'
require_relative '../lib/authoring/set_names'

ROOT = File.expand_path('..', __dir__)
DEFAULT_MODEL = AcpClient::DEFAULT_MODEL
options = {
  batch_size: 25, parallel: 4, max_retries: 2, timeout: 1800, data_root: ROOT, date: Date.today.iso8601,
  commit: true, checkpoint: true, provider: DEFAULT_MODEL[:provider], source: 'bccwj'
}
provider_given = false
SOURCES = %w[bccwj jmdict common narrow].freeze
OptionParser.new do |cli|
  cli.banner = 'Usage: author_cycle.rb --tag TAG (--next N | --sources FILE | --min-rank N --limit N) [options]'
  cli.on('--tag TAG', 'Work directory name under tmp/') { |v| options[:tag] = v }
  cli.on('--source NAME', SOURCES, "Selection source: #{SOURCES.join(' | ')} (default: bccwj)") { |v| options[:source] = v }
  cli.on('--next N', Integer, 'Selection: N words, continuing from the last rank in the ledgers') { |v| options[:next] = v }
  cli.on('--sources FILE', 'Use an existing selection instead of selecting') { |v| options[:sources] = v }
  cli.on('--min-rank N', Integer, 'Selection: minimum rank in the source order') { |v| options[:min_rank] = v }
  cli.on('--limit N', Integer, 'Selection: number of words') { |v| options[:limit] = v }
  cli.on('--ranks FROM-TO', 'Selection: every unadded word in this JMdict rank range (implies --source jmdict)') { |v| options[:ranks] = v }
  cli.on('--provider NAME', "antigravity | claude | codex (default: #{options[:provider]})") do |v|
    options[:provider] = v
    provider_given = true
  end
  cli.on('--model ID', "Model id as scripts/acp_models.rb lists it (default: #{DEFAULT_MODEL[:model]})") { |v| options[:model] = v }
  cli.on('--effort LEVEL', 'Reasoning effort (thought_level option)') { |v| options[:effort] = v }
  cli.on('--home DIR', 'Account config dir (CLAUDE_CONFIG_DIR / CODEX_HOME / GEMINI_HOME)') { |v| options[:home] = v }
  cli.on('--account NAME', 'Antigravity account: main or NAME for ~/.gemini-acp-NAME') { |v| options[:account] = v }
  cli.on('--batch-size N', Integer, "Words per model call (default: #{options[:batch_size]})") { |v| options[:batch_size] = v }
  cli.on('--batches N', Integer, 'Stop after N batches (trial runs)') { |v| options[:batches] = v }
  cli.on('--parallel N', Integer, "Model calls at once (default: #{options[:parallel]})") { |v| options[:parallel] = v }
  cli.on('--examples N', Integer, 'Examples per word: 3 or 1 (default: 3 below 70,000 entries, then 1; none with --source narrow)') do |v|
    options[:examples] = v
  end
  cli.on('--max-retries N', Integer, "Retries for failing words (default: #{options[:max_retries]})") { |v| options[:max_retries] = v }
  cli.on('--timeout SEC', Integer, "Per call (default: #{options[:timeout]})") { |v| options[:timeout] = v }
  cli.on('--replay', 'Reuse saved replies in tmp/<tag>/; call the model only where none is saved') { options[:replay] = true }
  cli.on('--offline', 'Like --replay, but write the unanswered prompts and stop instead of calling the model') do
    options[:replay] = options[:offline] = true
  end
  cli.on('--no-commit', 'Render into tmp/<tag>/entries and check only; no commits') { options[:commit] = false }
  cli.on('--no-checkpoint', 'Skip ledgers, PROGRESS.md and accents at the end') { options[:checkpoint] = false }
  cli.on('--date YYYY-MM-DD', 'CREATED_AT and ledger date (default: today)') { |v| options[:date] = v }
  cli.on('--data-root DIR', 'Checkout holding sources/ and tmp/ caches (default: this repo)') { |v| options[:data_root] = File.expand_path(v) }
end.parse!
if options[:ranks]
  abort 'Use --ranks without --next, --sources, --min-rank or --limit.' if options.values_at(:next, :sources, :min_rank, :limit).any?
  abort '--ranks works only with --source jmdict.' unless %w[bccwj jmdict].include?(options[:source])
  begin
    options[:min_rank], options[:max_rank] = Authoring::SetNames.parse_ranks(options[:ranks])
  rescue ArgumentError => e
    abort e.message
  end
  options[:source] = 'jmdict'
  options[:tag] ||= "jmdict-#{options[:ranks]}"
  options[:limit] = options[:max_rank] - options[:min_rank] + 1
end
abort 'Provide --tag.' unless options[:tag]
abort '--offline needs --provider: name the one that writes the replies.' if options[:offline] && !provider_given
abort '--examples must be 1 or 3.' if options[:examples] && ![1, 3].include?(options[:examples])
options[:examples] ||= 0 if options[:source] == 'narrow'
if options[:account]
  abort 'Use --account or --home, not both.' if options[:home]
  begin
    options[:home] = AcpClient.account_home(options[:provider], options[:account])
  rescue AcpClient::Error => e
    abort e.message
  end
end
if options[:provider] == DEFAULT_MODEL[:provider] && options[:model].nil?
  options[:model] = DEFAULT_MODEL[:model]
  options[:effort] ||= DEFAULT_MODEL[:effort]
end

Dir.chdir(ROOT)
if options[:next]
  # BCCWJ ranks tie (one rank, several lemmas), so that resume is inclusive.
  # Selectors skip words that already have entries.
  options[:min_rank] ||=
    case options[:source]
    when 'common', 'narrow', 'jmdict' then 1
    else
      Authoring::SetNames.last_bccwj_rank || abort('No BCCWJ ledger found; use --min-rank.')
    end
  options[:limit] ||= options[:next]
end
work = File.join('tmp', options[:tag])
FileUtils.mkdir_p(work)
data = ->(path) { File.join(options[:data_root], path) }
ENV['JIBIKI_CACHE_DIR'] ||= data.('tmp/cache')
ENV['JMDICT_PATH'] ||= data.(BccwjBatch::DEFAULT_JMDICT_PATH)

def run!(*cmd)
  system(*cmd) || abort("failed: #{cmd.join(' ')}")
end

def jb_command
  return [ENV['JB']] if ENV['JB'].to_s != ''

  native = File.join(ROOT, 'tools/jb/build/bin/jb')
  File.executable?(native) ? [native] : [RbConfig.ruby, File.join(ROOT, 'tools/jb/bin/jb.rb')]
end

# Cloud sessions may commit as Claude, and the ledgers record commit SHAs, so
# the author has to be right before the first commit.
if options[:commit]
  %w[AUTHOR COMMITTER].each do |role|
    next unless ENV["GIT_#{role}_EMAIL"].to_s.end_with?('@anthropic.com')

    %w[NAME EMAIL].each { |field| ENV.delete("GIT_#{role}_#{field}") }
  end
  system({ 'CLAUDE_PROJECT_DIR' => ROOT }, 'sh', File.join(ROOT, '.claude/hooks/git-identity.sh'))
  if `git var GIT_AUTHOR_IDENT; git var GIT_COMMITTER_IDENT`.include?('@anthropic.com')
    abort 'Commits would be authored by Claude: set git user.name and user.email first.'
  end
end

# --- selection -------------------------------------------------------------
sources_path = options[:sources] || File.join(work, 'sources.json')
baseline_path = File.join(work, 'baseline')
File.write(baseline_path, `git rev-parse HEAD`) if options[:commit] && !File.exist?(baseline_path)
unless File.exist?(sources_path)
  abort 'Provide --next, --sources or --min-rank and --limit.' unless options[:min_rank] && options[:limit]
  range = ['--min-rank', options[:min_rank].to_s, '--limit', options[:limit].to_s]
  caches = ['--jmdict-cache', data.(BccwjBatch::DEFAULT_JMDICT_CACHE), '--warodai-cache', data.(BccwjBatch::DEFAULT_WARODAI_CACHE)]
  if options[:source] != 'bccwj'
    pool = options[:source] == 'common' ? ['--common', data.(BccwjBatch::DEFAULT_JMDICT_PATH)] : []
    pool = ['--narrow'] if options[:source] == 'narrow'
    range += ['--max-rank', options[:max_rank].to_s] if options[:max_rank]
    run!(RbConfig.ruby, 'scripts/select_jmdict.rb', *pool, *range, *caches, '--output', sources_path)
  else
    run!(RbConfig.ruby, 'scripts/select_bccwj.rb', *range, '--bccwj', data.(BccwjBatch::DEFAULT_BCCWJ_PATH), *caches,
         '--output', sources_path)
  end
end
sources = JSON.parse(File.read(sources_path, encoding: 'UTF-8'))
if sources.empty?
  FileUtils.rm_f(sources_path) unless options[:sources]
  puts 'Nothing to add from this source.'
  exit 0
end
unless options[:commit]
  # Trial runs render beside the work files, never into entries/.
  sources.each { |row| row['path'] = File.join(work, row['path']) }
end

sha_path = File.join(work, 'sha256')
unless File.exist?(sha_path)
  File.write(sha_path, DictionarySources::Jmdict.new(data.(BccwjBatch::DEFAULT_JMDICT_PATH)).archive_sha256)
end
state_path = File.join(work, 'state.json')
state = File.exist?(state_path) ? JSON.parse(File.read(state_path)) : { 'done' => [] }
unless state['examples'] || state['entries']
  if options[:examples]
    state['examples'] = options[:examples]
  else
    state['entries'] = Authoring::ExamplePolicy.entry_count
  end
  File.write(state_path, JSON.pretty_generate(state))
end
if options[:examples] && options[:examples] != state['examples']
  abort "This cycle started with #{state['examples'] || 'automatic'} example(s) per word; rerun it without --examples."
end
batches = sources.each_slice(options[:batch_size]).to_a
# Example sentences per word, one count per batch.
examples = if state['examples']
             batches.map { state['examples'] }
           else
             Authoring::ExamplePolicy.per_batch(state['entries'], words: sources.size, batch_size: options[:batch_size])
           end
puts "examples per word: #{examples.tally.map { |count, n| "#{count} in #{n} batch(es)" }.join(', ')}"
renderers = examples.uniq.to_h do |count|
  [count, BccwjBatch::Renderer.new(sources:, sha256: File.read(sha_path).strip, created_at: options[:date],
                                   examples: count, author_id: options[:provider])]
end
renderer_for = ->(batch) { renderers.fetch(examples.fetch(batch - 1)) }

# --- model -----------------------------------------------------------------
call_log = Hash.new(0)
Unanswered = Class.new(StandardError)
CHECKS = Mutex.new
llm = lambda do |batch|
  lambda do |system:, user:|
    attempt = (call_log[batch] += 1)
    stem = File.join(work, format('reply-%02d-%d', batch, attempt))
    File.write("#{stem}.prompt.txt", "#{system}\n---\n#{user}")
    # A reply written elsewhere (another session, the Antigravity app) is
    # used as is; a retry it did not answer goes to the model.
    if options[:replay] && File.exist?("#{stem}.txt")
      next AcpClient::Result.new(text: File.read("#{stem}.txt", encoding: 'UTF-8'), seconds: 0)
    end
    raise Unanswered, stem if options[:offline]

    client = AcpClient.new(provider: options[:provider], model: options[:model], effort: options[:effort],
                           home: options[:home], timeout: options[:timeout])
    # The call is the only part that runs in parallel: the checks around it
    # share lazily opened indexes, so they take turns under CHECKS.
    CHECKS.unlock
    begin
      client.prompt(system:, user:).tap { |result| File.write("#{stem}.txt", result.text) }
    ensure
      CHECKS.lock
    end
  end
end
analyzer = system('which mecab > /dev/null 2>&1') ? Authoring::Reading::Mecab.new : nil

usage_path = File.join(work, 'usage.tsv')
unless File.exist?(usage_path)
  File.write(usage_path, "batch\tattempt\tprovider\tmodel\twords\tfailed\tseconds\tchars_in\tchars_out\t" \
                         "input_tokens\toutput_tokens\tcached_read\tcost_usd\ttool_calls\n")
end
log_attempts = lambda do |batch, attempts|
  File.open(usage_path, 'a') do |f|
    attempts.each_with_index do |a, i|
      usage = a.usage || {}
      cost = a.usage_update&.dig('cost', 'amount')
      f.puts [batch, i + 1, options[:provider], options[:model] || 'default', a.items, a.failed, a.seconds,
              a.chars_in, a.chars_out, usage['inputTokens'], usage['outputTokens'], usage['cachedReadTokens'],
              cost&.round(5), a.tool_calls].join("\t")
    end
  end
end

# --- batches ---------------------------------------------------------------
# Authors one batch (in a worker thread) and saves its payload, usage and
# reading flags as soon as it is done, so a later stop loses no finished call.
# Returns the words still failing.
author_batch = lambda do |batch, rows|
  payload_path = File.join(work, format('batch-%02d.json', batch))
  payload = File.exist?(payload_path) ? JSON.parse(File.read(payload_path, encoding: 'UTF-8')) : {}
  wanted = rows.each_with_index.to_h { |row, i| [(i + 1).to_s, row] }.reject { |n, _| payload.key?(n) }
  next {} if wanted.empty?

  author = Authoring::BatchAuthor.new(llm: llm.(batch), renderer: renderer_for.(batch), max_retries: options[:max_retries], analyzer:)
  begin
    outcome = CHECKS.synchronize { author.author(wanted) }
  rescue Unanswered => e
    next e
  end
  CHECKS.synchronize do
    log_attempts.(batch, outcome.attempts)
    payload = payload.merge(outcome.payload).sort_by { |n, _| n.to_i }.to_h
    File.write(payload_path, JSON.pretty_generate(payload))
    File.open(File.join(work, 'reading-flags.jsonl'), 'a') do |f|
      outcome.reading_flags.each { |flag| f.puts(flag.merge('batch' => batch).to_json) }
    end
    unless outcome.failures.empty?
      File.write(File.join(work, format('failures-%02d.json', batch)), JSON.pretty_generate(outcome.failures))
    end
  end
  outcome.failures
end

todo = batches.each_with_index.map { |rows, idx| [idx + 1, rows] }
todo.reject! { |batch, _| state['done'].include?(batch) }
todo.select! { |batch, _| batch <= options[:batches] } if options[:batches]
# Commits stay in source order: each batch waits for its own call only.
# A batch with words still failing is not committed, and neither is any
# batch after it, but authoring goes on so one rerun can retry every
# failing word and commit the rest from the saved payloads.
author_job = ->(job) { author_batch.(*job) }
failed = {}
unanswered = []
Authoring::OrderedPool.each(todo, size: options[:parallel], work: author_job) do |(batch, rows), failures|
  if failures.is_a?(Unanswered)
    unanswered << failures.message
    next
  end
  unless failures.empty?
    failed[batch] = failures
    warn "batch #{batch}: #{failures.size} word(s) still failing after retries " \
         "(#{failures.keys.join(', ')}); see #{work}/failures-#{format('%02d', batch)}.json"
  end
  next unless failed.empty? && unanswered.empty?

  payload = JSON.parse(File.read(File.join(work, format('batch-%02d.json', batch)), encoding: 'UTF-8'))
  paths = CHECKS.synchronize do
    rows.each_with_index.map { |row, i| renderer_for.(batch).render_item(row:, data: payload.fetch((i + 1).to_s)) }
  end
  run!(*jb_command, 'check', '--yanagi', '--emacs', *paths)
  run!(*jb_command, 'commit', *paths) if options[:commit]
  state['done'] << batch
  File.write(state_path, JSON.pretty_generate(state))
  puts "batch #{batch}/#{batches.size}: #{rows.size} words #{options[:commit] ? 'committed' : 'checked'}"
end

unless unanswered.empty?
  puts "#{unanswered.size} prompt(s) to answer; write each reply to its file, then rerun the same command:"
  unanswered.each { |stem| puts "  #{stem}.prompt.txt -> #{stem}.txt" }
  exit 3
end
unless failed.empty?
  words = failed.values.sum(&:size)
  abort "#{words} word(s) in #{failed.size} batch(es) still failing (#{failed.keys.join(', ')}); " \
        "batches from #{failed.keys.min} on are authored but not committed. " \
        "Fix #{work}/batch-NN.json by hand or rerun to retry the failing words and commit the rest."
end

finished = state['done'].size == batches.size
exit 0 unless finished && options[:commit] && options[:checkpoint] && !state['checkpointed']

# --- checkpoint and accents ------------------------------------------------
sets = (sources.size / 100.0).ceil
if options[:ranks]
  range = "JMdict ranks #{options[:ranks]}"
  ledgers = Authoring::SetNames.range_ledger_paths(options[:ranks], sets)
  names = Authoring::SetNames.range_set_names(options[:ranks], sets)
  # Every cycle appends to PROGRESS.md, so parallel branches would conflict there.
  progress = File.join(work, 'progress.md')
else
  first = Authoring::SetNames.next_set_number
  range = sets == 1 ? "set #{first}" : "sets #{first}-#{first + sets - 1}"
  ledgers = Authoring::SetNames.ledger_paths(options[:date], sets)
  names = (first...(first + sets)).map { |n| Authoring::SetNames.ordinal(n) }
  progress = 'PROGRESS.md'
end
run!(*jb_command, 'checkpoint', '--sources', sources_path, '--baseline', baseline_path,
     *ledgers.flat_map { |l| ['--ledger', l] }, '--set-names', names.join(','), '--progress', progress, '--date', options[:date],
     '--batch-size', options[:batch_size].to_s, '--examples-per-word', (examples.uniq.one? ? examples.first : examples.join(',')).to_s)
run!('git', 'add', *([progress] unless options[:ranks]), *ledgers)
run!('git', 'commit', '-q', '-m', "docs: record #{range} vocabulary selection and commit ledgers")
run!(RbConfig.ruby, 'scripts/import_kanjium_accents.rb', '--accents', data.('sources/kanjium/accents.txt'))
unless `git status --porcelain entries`.strip.empty?
  run!('git', 'add', 'entries')
  run!('git', 'commit', '-q', '-m', "feat: import Kanjium pitch accents for #{range}")
end
state['checkpointed'] = true
File.write(state_path, JSON.pretty_generate(state))
puts "#{range} recorded"
