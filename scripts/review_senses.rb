#!/usr/bin/env ruby
# frozen_string_literal: true

# Asks the model which sense each example of a finished cycle shows, without
# telling it the answer (Authoring::SenseReview), and prints the sentences that
# do not show the word's main sense: batch/item, JMdict id, word, main sense,
# senses seen (0: none of them; ?: no answer), sentence, translation. The same
# rows go to tmp/<tag>/sense-flags.jsonl. Replies are kept in tmp/<tag>/, so a
# rerun asks only for what is missing. --offline calls no model: it writes the
# prompts without a saved reply and exits with status 3, like author_cycle.rb.
#
#   LANG=en_US.UTF-8 ruby scripts/review_senses.rb tmp/<tag>

require 'json'
require 'optparse'
require_relative '../lib/acp_client'
require_relative '../lib/authoring/ordered_pool'
require_relative '../lib/authoring/sense_review'

options = { batch_size: 25, words: 100, parallel: 4 }.merge(AcpClient::DEFAULT_MODEL)
OptionParser.new do |cli|
  cli.banner = 'Usage: review_senses.rb [options] tmp/TAG'
  cli.on('--batch-size N', Integer, "The cycle's words per batch (default: #{options[:batch_size]})") { |v| options[:batch_size] = v }
  cli.on('--words N', Integer, "Words per model call (default: #{options[:words]})") { |v| options[:words] = v }
  cli.on('--parallel N', Integer, "Model calls at once (default: #{options[:parallel]})") { |v| options[:parallel] = v }
  cli.on('--provider NAME', "Default: #{options[:provider]}") { |v| options.merge!(provider: v, model: nil, effort: nil) }
  cli.on('--model ID', "Default: #{options[:model]}") { |v| options[:model] = v }
  cli.on('--home DIR', 'Account config dir, as for author_cycle.rb') { |v| options[:home] = v }
  cli.on('--offline', 'Write the unanswered prompts and stop instead of calling the model') { options[:offline] = true }
end.parse!
work = ARGV.first
abort 'Give the tmp/<tag> directory of a cycle.' unless work && File.exist?(File.join(work, 'sources.json'))

rows = JSON.parse(File.read(File.join(work, 'sources.json'), encoding: 'UTF-8'))
items = rows.each_slice(options[:batch_size]).with_index(1).flat_map do |batch_rows, batch|
  payload = JSON.parse(File.read(File.join(work, format('batch-%02d.json', batch)), encoding: 'UTF-8'))
  batch_rows.each_with_index.map do |row, i|
    ["#{batch}/#{i + 1}", [row, payload.fetch((i + 1).to_s)]]
  end
end
items.reject! { |_, (_, data)| data['examples'].empty? }

slices = items.each_slice(options[:words]).with_index(1).to_a
number_items = ->(slice) { slice.each_with_index.to_h { |(_, item), i| [(i + 1).to_s, item] } }
reply_path = ->(index) { File.join(work, format('senses-%02d.txt', index)) }

if options[:offline]
  unanswered = slices.reject { |_, index| File.exist?(reply_path.(index)) }
  unanswered.each do |slice, index|
    prompt = Authoring::SenseReview.prompt(number_items.(slice))
    path = reply_path.(index).sub(/txt\z/, 'prompt.txt')
    File.write(path, "#{prompt[:system]}\n#{prompt[:user]}\n")
    warn "#{path} -> #{reply_path.(index)}"
  end
  exit 3 if unanswered.any?
end

ask = lambda do |(slice, index)|
  numbered = number_items.(slice)
  reply = reply_path.(index)
  unless File.exist?(reply)
    client = AcpClient.new(provider: options[:provider], model: options[:model], effort: options[:effort], home: options[:home])
    File.write(reply, client.prompt(**Authoring::SenseReview.prompt(numbered)).text)
  end
  answers = Authoring::SenseReview.parse(File.read(reply, encoding: 'UTF-8'))
  Authoring::SenseReview.flags(numbered, answers).map { |f| f.merge('number' => slice[f['number'].to_i - 1].first) }
end
flags = Authoring::OrderedPool.each(slices, size: options[:parallel], work: ask)
                              .flat_map { |_, found| found }

File.write(File.join(work, 'sense-flags.jsonl'), flags.map { |f| "#{f.to_json}\n" }.join)
flags.each do |f|
  puts [f['number'], f['jmdict_id'], f['written'], f['primary'], f['senses']&.join(',') || '?', f['ja'], f['uk']].join("\t")
end
warn "#{flags.size} of #{items.sum { |_, (_, data)| data['examples'].size }} sentences flagged"
