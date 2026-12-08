#!/usr/bin/env ruby
# frozen_string_literal: true

# Checks a subject glossary (glossaries/*.json): its shape, its Ukrainian
# against the house transliteration (yanagi, tier 1), and, when the JMdict
# archive is on disk, that every link points at an entry with the term's
# spelling and reading and at exactly its shogi senses.
#
#   ruby scripts/check_glossary.rb [glossaries/shogi.json ...]

require 'yanagi'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/glossary'
require_relative 'source_cli'

paths = ARGV.empty? ? Dir[File.join(SourceCLI::REPO_ROOT, 'glossaries', '*.json')].sort : ARGV
jmdict_path = SourceCLI::JMDICT_PATH
failed = false

paths.each do |path|
  glossary = Glossary.load(path)
  problems = Glossary.structure_problems(glossary)
  problems.concat(Glossary.spelling_problems(glossary, Yanagi::Audit)) if problems.empty?
  if problems.empty? && File.exist?(jmdict_path)
    ids = glossary['terms'].filter_map { |term| term['jmdict_id'] }.uniq
    found = DictionarySources::Jmdict.new(jmdict_path).lookup_many(ids.map { |id| { ent_seq: id } })
    entries = ids.zip(found).to_h { |id, (entry)| [id.to_s, entry] }.compact
    problems.concat(Glossary.link_problems_against(glossary, entries))
  elsif problems.empty?
    warn "#{path}: no JMdict archive at #{jmdict_path}, links not checked"
  end

  if problems.empty?
    puts "#{path}: #{glossary['terms'].length} terms ok"
  else
    failed = true
    puts "#{path}:", problems.map { |problem| "  #{problem}" }
  end
end
exit(failed ? 2 : 0)
