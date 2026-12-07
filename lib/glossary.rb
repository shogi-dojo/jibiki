# frozen_string_literal: true

require 'json'

# A subject glossary: terms of one domain (shogi) kept beside the entries
# rather than as entries. Many terms have no JMdict entry, and many more are
# everyday words whose subject meaning is no JMdict sense, so a term carries
# its own Ukrainian (and English) text and only points at the entry, and the
# senses, it belongs to when JMdict has them. See docs/glossaries.md.
module Glossary
  SHOGI_CATEGORIES = %w[
    pieces rules moves openings castles tactics endgame problems judgement
    game world variants slang
  ].freeze

  REQUIRED = %w[ja kana romaji category uk en].freeze
  OPTIONAL = %w[note jmdict_id senses].freeze
  # Kana, with the marks pattern terms use: ～ for the word they attach to, ○
  # for a piece, a hyphen for a prefix.
  KANA = /\A[\p{Hiragana}\p{Katakana}ー・～○\- ]+\z/
  SENSE_ID = /\As-(\d+)-(\d{3})\z/

  # Native Ukrainian words that look like a Japanese word spelt the wrong
  # way to the transliteration audit («того» against 東郷 → тоґо).
  NATIVE_UKRAINIAN = %w[того].freeze

  module_function

  def load(path)
    JSON.parse(File.read(path, encoding: 'UTF-8'))
  end

  # Writes the glossary in a fixed shape: one term per line, so a diff shows
  # exactly which terms changed.
  def dump(glossary)
    head = glossary.except('terms')
    lines = glossary.fetch('terms').map { |term| "    #{JSON.generate(term)}" }
    body = JSON.pretty_generate(head).delete_suffix("\n}")
    "#{body},\n  \"terms\": [\n#{lines.join(",\n")}\n  ]\n}\n"
  end

  # Problems with the file's own shape, which need no JMdict: fields, NFC,
  # unique headwords, known categories, well-formed links.
  def structure_problems(glossary)
    problems = []
    domain = glossary['domain']
    problems << "unknown domain #{domain.inspect}" unless domain == 'shogi'
    problems << 'license must be CC-BY-SA-4.0' unless glossary['license'] == 'CC-BY-SA-4.0'
    terms = glossary['terms']
    return problems << 'terms must be an array' unless terms.is_a?(Array)

    seen = {}
    terms.each_with_index do |term, index|
      label = "term #{index + 1} (#{term.is_a?(Hash) ? term['ja'] : '?'})"
      next problems << "#{label}: not an object" unless term.is_a?(Hash)

      problems.concat(term_problems(term).map { |problem| "#{label}: #{problem}" })
      ja = term['ja']
      problems << "#{label}: duplicate of term #{seen[ja] + 1}" if seen.key?(ja)
      seen[ja] ||= index
    end
    problems
  end

  def term_problems(term)
    problems = []
    unknown = term.keys - REQUIRED - OPTIONAL
    problems << "unknown fields #{unknown.join(', ')}" unless unknown.empty?
    (REQUIRED + %w[note]).each do |key|
      next if key == 'note' && !term.key?(key)

      value = term[key]
      next problems << "#{key} is missing" unless value.is_a?(String) && !value.empty?

      problems << "#{key} is not NFC" unless value.unicode_normalized?(:nfc)
      problems << "#{key} has surrounding whitespace" unless value == value.strip
    end
    problems << 'kana is not kana' if term['kana'].is_a?(String) && !term['kana'].match?(KANA)
    problems << "unknown category #{term['category'].inspect}" unless SHOGI_CATEGORIES.include?(term['category'])
    problems.concat(link_problems(term))
  end

  def link_problems(term)
    id = term['jmdict_id']
    senses = term['senses']
    return senses.nil? ? [] : ['senses without jmdict_id'] if id.nil?
    return ['jmdict_id must be a positive integer'] unless id.is_a?(Integer) && id.positive?
    return [] if senses.nil?
    return ['senses must be a non-empty array'] unless senses.is_a?(Array) && !senses.empty?

    senses.filter_map do |sense|
      match = sense.to_s.match(SENSE_ID)
      "sense #{sense.inspect} is not s-#{id}-NNN" unless match && match[1].to_i == id
    end
  end

  # Ukrainian written against the house transliteration (Polivanov's
  # «сьогі», «джосекі»), from scanner.scan_text as Yanagi::Audit answers it.
  def spelling_problems(glossary, scanner)
    glossary.fetch('terms').flat_map do |term|
      %w[uk note].flat_map do |key|
        scanner.scan_text(term[key].to_s, tier2: false).filter_map do |finding|
          next if NATIVE_UKRAINIAN.include?(finding.token.downcase)

          fix = finding.canonical ? " (use '#{finding.canonical}')" : ''
          "#{term['ja']}: #{key} has '#{finding.token}'#{fix}"
        end
      end
    end
  end

  # Links checked against JMdict: the entry has the term's spelling and
  # reading, and each linked sense applies to them and carries the shogi field.
  # entries: { ent_seq (String) => parsed JMdict entry } as
  # DictionarySources::Jmdict returns them.
  def link_problems_against(glossary, entries)
    glossary.fetch('terms').flat_map do |term|
      id = term['jmdict_id']
      next [] unless id

      entry = entries[id.to_s]
      next ["#{term['ja']}: JMdict has no entry #{id}"] unless entry
      next ["#{term['ja']}: entry #{id} has no form #{term['ja']}【#{term['kana']}】"] unless matches?(entry, term)

      wanted = Array(term['senses'])
      actual = shogi_senses(entry, term)
      next [] if wanted.sort == actual.sort

      ["#{term['ja']}: senses #{wanted.inspect} should be #{actual.inspect}"]
    end
  end

  # How each term is resolved against JMdict. candidates: the entries whose
  # forms include the term's spelling and reading. One candidate is the link;
  # of several, the one with a shogi sense wins when it is the only one; else
  # the term stays unlinked rather than guessed.
  def resolve(term, candidates)
    term = term.except('jmdict_id', 'senses')
    matching = candidates.select { |entry| matches?(entry, term) }
    matching = matching.select { |entry| shogi_senses(entry, term).any? } if matching.length > 1
    return term unless matching.length == 1

    entry = matching.first
    senses = shogi_senses(entry, term)
    term['jmdict_id'] = entry[:ent_seq].to_i
    term['senses'] = senses unless senses.empty?
    term
  end

  # The spelling to look a term up by: kana-only words have no written form.
  def lookup_query(term)
    { written: kana_only?(term) ? nil : term['ja'], reading: term['kana'] }
  end

  def kana_only?(term) = term['ja'] == term['kana']

  def matches?(entry, term)
    readings = entry[:readings].map { |reading| reading[:text] }
    return false unless readings.include?(term['kana'])
    return true if kana_only?(term)

    entry[:written_forms].any? { |form| form[:text] == term['ja'] }
  end

  # The entry's shogi senses that apply to the term's spelling and reading
  # (JMdict's stagk and stagr), as Org sense IDs.
  def shogi_senses(entry, term)
    entry[:senses].filter_map do |sense|
      next unless sense[:fields].include?('shogi')
      next unless applies?(sense[:applies_to_readings], term['kana'])
      next unless kana_only?(term) || applies?(sense[:applies_to_written_forms], term['ja'])

      format('s-%<id>d-%<index>03d', id: entry[:ent_seq].to_i, index: sense[:index])
    end
  end

  def applies?(restrictions, text) = restrictions.empty? || restrictions.include?(text)
end
