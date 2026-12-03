#!/usr/bin/env ruby
# frozen_string_literal: true

# Prints the reading flags of a cycle that are worth a look, one per line:
# batch/item, model span, MeCab span, sentence. Known MeCab mistakes and
# pairs of valid readings are left out (Authoring::ReadingReview).
#
#   LANG=en_US.UTF-8 ruby scripts/review_reading_flags.rb tmp/<tag>/reading-flags.jsonl
#   … --batches 18,23-40     only those batches

require 'json'
require 'optparse'
require_relative '../lib/authoring/reading_review'

batches = nil
OptionParser.new do |cli|
  cli.banner = 'Usage: review_reading_flags.rb [--batches LIST] FLAGS.jsonl'
  cli.on('--batches LIST', 'Only these batches, e.g. 18,23-40') do |list|
    batches = list.split(',').flat_map do |part|
      first, last = part.split('-', 2).map { Integer(_1) }
      (first..(last || first)).to_a
    end
  end
end.parse!
abort 'Give the reading-flags.jsonl path.' if ARGV.empty?

flags = ARGF.each_line.map { JSON.parse(_1) }
flags.select! { |flag| batches.include?(flag['batch'].to_i) } if batches
Authoring::ReadingReview.review(flags).each do |flag, model, analyzer|
  puts [[flag['batch'], flag['number']].join('/'), model, analyzer, flag['ja']].join("\t")
end
