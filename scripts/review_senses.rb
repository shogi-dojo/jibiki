#!/usr/bin/env ruby
# frozen_string_literal: true

# Asks the model which sense each example shows, without telling it the answer
# (Authoring::SenseReview), and prints the sentences that do not show the sense
# they stand under: item, JMdict id, word, its sense, senses seen (0: none of
# them; ?: no answer), sentence, translation. The same rows go to
# tmp/<tag>/sense-flags.jsonl. Replies are kept in tmp/<tag>/ under a digest of
# the question, so a rerun asks only about words that changed. --offline calls
# no model: it writes the prompts without a saved reply and exits with status 3,
# like author_cycle.rb.
#
#   LANG=en_US.UTF-8 ruby scripts/review_senses.rb tmp/<tag>                  # a finished cycle
#   LANG=en_US.UTF-8 ruby scripts/review_senses.rb --common 1-3000 tmp/<tag>  # entries/, commonest first

require 'digest'
require 'fileutils'
require 'json'
require 'optparse'
require 'sqlite3'
require_relative '../lib/acp_client'
require_relative '../lib/authoring/ordered_pool'
require_relative '../lib/authoring/sense_review'
require_relative '../lib/bccwj_batch'
require_relative '../lib/jmdict_selector'
require_relative '../lib/org_entry'

options = { batch_size: 25, jmdict_cache: BccwjBatch::DEFAULT_JMDICT_CACHE, words: 100, parallel: 4 }.merge(AcpClient::DEFAULT_MODEL)
OptionParser.new do |cli|
  cli.banner = 'Usage: review_senses.rb [options] tmp/TAG'
  cli.on('--common FROM-TO', /\A(\d+)-(\d+)\z/, 'Review these entries/ words, counted by JMdict priority, instead of a cycle') do |_, from, to|
    options[:common] = (from.to_i - 1)...to.to_i
  end
  cli.on('--jmdict-cache PATH', "For --common (default: #{options[:jmdict_cache]})") { |v| options[:jmdict_cache] = v }
  cli.on('--batch-size N', Integer, "The cycle's words per batch (default: #{options[:batch_size]})") { |v| options[:batch_size] = v }
  cli.on('--words N', Integer, "Words per model call (default: #{options[:words]})") { |v| options[:words] = v }
  cli.on('--parallel N', Integer, "Model calls at once (default: #{options[:parallel]})") { |v| options[:parallel] = v }
  cli.on('--provider NAME', "Default: #{options[:provider]}") { |v| options.merge!(provider: v, model: nil, effort: nil) }
  cli.on('--model ID', "Default: #{options[:model]}") { |v| options[:model] = v }
  cli.on('--home DIR', 'Account config dir, as for author_cycle.rb') { |v| options[:home] = v }
  cli.on('--offline', 'Write the unanswered prompts and stop instead of calling the model') { options[:offline] = true }
end.parse!
work = ARGV.first or abort 'Give a tmp/<tag> directory.'
review = Authoring::SenseReview

if options[:common]
  FileUtils.mkdir_p(work)
  paths = Dir.glob('entries/*/*.org').to_h { |path| [File.basename(path).to_i, path] }
  db = SQLite3::Database.new(options[:jmdict_cache], readonly: true)
  ids = BccwjBatch::JmdictSelector.common_ids(db) & paths.keys
  items = ids[options[:common]].to_a.map { |id| [id.to_s, review.from_entry(OrgEntry.load(paths[id]))] }
else
  sources = File.join(work, 'sources.json')
  abort "#{sources} not found: give the directory of a cycle, or --common." unless File.exist?(sources)
  rows = JSON.parse(File.read(sources, encoding: 'UTF-8'))
  items = rows.each_slice(options[:batch_size]).with_index(1).flat_map do |batch_rows, batch|
    payload = JSON.parse(File.read(File.join(work, format('batch-%02d.json', batch)), encoding: 'UTF-8'))
    batch_rows.each_with_index.map { |row, i| ["#{batch}/#{i + 1}", review.from_cycle(row, payload.fetch((i + 1).to_s))] }
  end
end
items.reject! { |_, item| item.examples.empty? }

slices = items.each_slice(options[:words]).to_a
number_items = ->(slice) { slice.each_with_index.to_h { |(_, item), i| [(i + 1).to_s, item] } }
reply_path = ->(question) { File.join(work, "senses-#{Digest::SHA256.hexdigest(question.values.join)[0, 12]}.txt") }

if options[:offline]
  questions = slices.map { |slice| review.prompt(number_items.(slice)) }
  unanswered = questions.reject { |question| File.exist?(reply_path.(question)) }
  unanswered.each do |question|
    reply = reply_path.(question)
    path = reply.sub(/txt\z/, 'prompt.txt')
    File.write(path, "#{question[:system]}\n#{question[:user]}\n")
    warn "#{path} -> #{reply}"
  end
  exit 3 if unanswered.any?
end

ask = lambda do |slice|
  numbered = number_items.(slice)
  question = review.prompt(numbered)
  reply = reply_path.(question)
  unless File.exist?(reply)
    client = AcpClient.new(provider: options[:provider], model: options[:model], effort: options[:effort], home: options[:home])
    File.write(reply, review.check(client.prompt(**question).text))
  end
  answers = review.parse(File.read(reply, encoding: 'UTF-8'))
  review.flags(numbered, answers).map { |f| f.merge('number' => slice[f['number'].to_i - 1].first) }
end
begin
  flags = Authoring::OrderedPool.each(slices, size: options[:parallel], work: ask)
                                .flat_map { |_, found| found }
rescue Authoring::SenseReview::NoAnswers => e
  abort "#{e.message}\nReplies so far are kept; rerun the same command to go on."
end

File.write(File.join(work, 'sense-flags.jsonl'), flags.map { |f| "#{f.to_json}\n" }.join)
flags.each do |f|
  puts [f['number'], f['jmdict_id'], f['written'], f['sense'], f['senses']&.join(',') || '?', f['ja'], f['uk']].join("\t")
end
warn "#{flags.size} of #{items.sum { |_, item| item.examples.size }} sentences flagged"
