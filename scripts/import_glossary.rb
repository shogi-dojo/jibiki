#!/usr/bin/env ruby
# frozen_string_literal: true

# Rebuilds glossaries/shogi.json from the main site's shogi vocabulary
# (japan_dojo_games: apps/main/src/content/shogi/vocabulary.json, the copy
# that is edited), linking each term to its JMdict entry and shogi senses.
# Running it again on the same inputs writes the same file.
#
#   ruby scripts/import_glossary.rb ../japan_dojo_games/apps/main/src/content/shogi/vocabulary.json

require 'optparse'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/glossary'
require_relative 'source_cli'

HEADER = {
  'domain' => 'shogi',
  'license' => 'CC-BY-SA-4.0',
  'sources' => [
    'Japanese Wikipedia, 将棋用語一覧 (CC BY-SA 4.0)',
    'Japanese Wiktionary, the shogi category (CC BY-SA 4.0)',
    'JMdict, the shogi field (CC BY-SA 4.0, EDRDG)',
    'The Japan Dojo club glossary'
  ],
  'edited_in' => 'japan_dojo_games: apps/main/src/content/shogi/vocabulary.json'
}.freeze

FIELDS = %w[ja kana romaji category uk note en].freeze

output = File.join(SourceCLI::REPO_ROOT, 'glossaries', 'shogi.json')
jmdict_path = SourceCLI::JMDICT_PATH
OptionParser.new do |parser|
  parser.banner = 'Usage: ruby scripts/import_glossary.rb [--output PATH] VOCABULARY_JSON'
  parser.on('--output PATH') { |value| output = value }
  parser.on('--jmdict PATH') { |value| jmdict_path = value }
end.parse!
source = ARGV.fetch(0) { abort 'give the path of the main site vocabulary.json' }

terms = JSON.parse(File.read(source, encoding: 'UTF-8')).map do |row|
  FIELDS.each_with_object({}) do |key, term|
    value = row[key]
    term[key] = value.unicode_normalize(:nfc).strip if value.is_a?(String) && !value.strip.empty?
  end
end

jmdict = DictionarySources::Jmdict.new(jmdict_path)
candidates = jmdict.lookup_many(terms.map { |term| Glossary.lookup_query(term) })
terms = terms.zip(candidates).map { |term, found| Glossary.resolve(term, found) }

glossary = HEADER.merge('terms' => terms)
problems = Glossary.structure_problems(glossary)
abort problems.join("\n") unless problems.empty?

File.write(output, Glossary.dump(glossary), encoding: 'UTF-8')
linked = terms.count { |term| term['jmdict_id'] }
senses = terms.count { |term| term['senses'] }
puts "#{output}: #{terms.length} terms, #{linked} linked to JMdict, #{senses} to a shogi sense"
