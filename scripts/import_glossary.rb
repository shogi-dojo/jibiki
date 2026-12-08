#!/usr/bin/env ruby
# frozen_string_literal: true

# Rebuilds a glossary (glossaries/<domain>.json) from the copy that is
# edited, linking each term to its JMdict entry and the senses with the
# domain's field. Running it again on the same inputs writes the same file.
#
#   ruby scripts/import_glossary.rb ../japan_dojo_games/apps/main/src/content/shogi/vocabulary.json
#   ruby scripts/import_glossary.rb --domain go ../dojo-platform/apps/igo/web/src/glossary/terms.json
#   ruby scripts/import_glossary.rb --domain mahjong ../dojo-platform/apps/riichi/web/src/glossary/terms.json

require 'optparse'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/glossary'
require_relative 'source_cli'

HEADERS = {
  'shogi' => {
    'sources' => [
      'Japanese Wikipedia, 将棋用語一覧 (CC BY-SA 4.0)',
      'Japanese Wiktionary, the shogi category (CC BY-SA 4.0)',
      'JMdict, the shogi field (CC BY-SA 4.0, EDRDG)',
      'The Japan Dojo club glossary'
    ],
    'edited_in' => 'japan_dojo_games: apps/main/src/content/shogi/vocabulary.json'
  },
  'go' => {
    'sources' => [
      'Japanese Wikipedia, 囲碁用語一覧 (CC BY-SA 4.0)',
      'Japanese Wiktionary, the go category (CC BY-SA 4.0)',
      'JMdict, the go field (CC BY-SA 4.0, EDRDG)',
      'The Japan Dojo club glossary'
    ],
    'edited_in' => 'dojo-platform: apps/igo/web/src/glossary/terms.json'
  },
  'mahjong' => {
    'sources' => [
      'Japanese Wikipedia, 麻雀用語一覧 (CC BY-SA 4.0)',
      'Japanese Wiktionary, the mahjong category (CC BY-SA 4.0)',
      'JMdict, the mahj field (CC BY-SA 4.0, EDRDG)',
      'The Japan Dojo club glossary'
    ],
    'edited_in' => 'dojo-platform: apps/riichi/web/src/glossary/terms.json'
  }
}.freeze

FIELDS = %w[ja kana romaji category uk note en].freeze

domain = 'shogi'
output = nil
jmdict_path = SourceCLI::JMDICT_PATH
OptionParser.new do |parser|
  parser.banner = 'Usage: ruby scripts/import_glossary.rb [--domain shogi|go|mahjong] [--output PATH] TERMS_JSON'
  parser.on('--domain DOMAIN', HEADERS.keys) { |value| domain = value }
  parser.on('--output PATH') { |value| output = value }
  parser.on('--jmdict PATH') { |value| jmdict_path = value }
end.parse!
source = ARGV.fetch(0) { abort 'give the path of the terms file that is edited' }
output ||= File.join(SourceCLI::REPO_ROOT, 'glossaries', "#{domain}.json")
field = Glossary::FIELDS.fetch(domain)

terms = JSON.parse(File.read(source, encoding: 'UTF-8')).map do |row|
  FIELDS.each_with_object({}) do |key, term|
    value = row[key]
    term[key] = value.unicode_normalize(:nfc).strip if value.is_a?(String) && !value.strip.empty?
  end
end

jmdict = DictionarySources::Jmdict.new(jmdict_path)
candidates = jmdict.lookup_many(terms.map { |term| Glossary.lookup_query(term) })
terms = terms.zip(candidates).map { |term, found| Glossary.resolve(term, found, field) }

glossary = { 'domain' => domain, 'license' => 'CC-BY-SA-4.0' }.merge(HEADERS.fetch(domain), 'terms' => terms)
problems = Glossary.structure_problems(glossary)
abort problems.join("\n") unless problems.empty?

File.write(output, Glossary.dump(glossary), encoding: 'UTF-8')
linked = terms.count { |term| term['jmdict_id'] }
senses = terms.count { |term| term['senses'] }
puts "#{output}: #{terms.length} terms, #{linked} linked to JMdict, #{senses} to a #{field} sense"
