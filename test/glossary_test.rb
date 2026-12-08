# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/glossary'

class GlossaryTest < Minitest::Test
  # Entries as DictionarySources::Jmdict parses them, reduced to what the
  # glossary reads.
  def entry(id, written:, readings:, senses:)
    {
      ent_seq: id.to_s,
      written_forms: written.map { |text| { text: } },
      readings: readings.map { |text| { text: } },
      senses: senses.each_with_index.map do |fields, index|
        fields = { fields: } unless fields.is_a?(Hash)
        { index: index + 1, applies_to_written_forms: [], applies_to_readings: [] }.merge(fields)
      end
    }
  end

  def anaguma = entry(1_254_550, written: %w[穴熊], readings: %w[あなぐま], senses: [[], [], %w[shogi]])
  def term(**overrides) = { 'ja' => '穴熊', 'kana' => 'あなぐま', 'romaji' => 'anaguma', 'category' => 'castles',
                            'uk' => 'Анаґума', 'en' => 'Anaguma' }.merge(overrides.transform_keys(&:to_s))

  def glossary(*terms) = { 'domain' => 'shogi', 'license' => 'CC-BY-SA-4.0', 'terms' => terms }

  def test_resolve_links_the_entry_and_its_shogi_sense
    resolved = Glossary.resolve(term, [anaguma])

    assert_equal 1_254_550, resolved['jmdict_id']
    assert_equal ['s-1254550-003'], resolved['senses']
  end

  def test_resolve_links_an_everyday_word_without_senses
    kireru = entry(1_384_860, written: %w[切れる], readings: %w[きれる], senses: [[]])
    resolved = Glossary.resolve(term(ja: '切れる', kana: 'きれる'), [kireru])

    assert_equal 1_384_860, resolved['jmdict_id']
    refute resolved.key?('senses')
  end

  def test_resolve_prefers_the_only_candidate_with_a_shogi_sense
    yagura = entry(1_559_990, written: %w[矢倉], readings: %w[やぐら], senses: [[], %w[shogi]])
    other = entry(2_413_520, written: %w[矢倉], readings: %w[やぐら], senses: [[]])
    resolved = Glossary.resolve(term(ja: '矢倉', kana: 'やぐら'), [other, yagura])

    assert_equal 1_559_990, resolved['jmdict_id']
  end

  def test_resolve_leaves_an_ambiguous_term_unlinked
    one = entry(1, written: %w[角], readings: %w[かく], senses: [[]])
    two = entry(2, written: %w[角], readings: %w[かく], senses: [[]])

    refute Glossary.resolve(term(ja: '角', kana: 'かく'), [one, two]).key?('jmdict_id')
  end

  def test_resolve_drops_stale_links
    resolved = Glossary.resolve(term(jmdict_id: 5, senses: ['s-5-001']), [])

    refute resolved.key?('jmdict_id')
    refute resolved.key?('senses')
  end

  def test_kana_only_terms_match_by_reading
    rocket = entry(1_147_220, written: [], readings: %w[ロケット], senses: [%w[shogi]])
    resolved = Glossary.resolve(term(ja: 'ロケット', kana: 'ロケット'), [rocket])

    assert_equal({ written: nil, reading: 'ロケット' }, Glossary.lookup_query(term(ja: 'ロケット', kana: 'ロケット')))
    assert_equal ['s-1147220-001'], resolved['senses']
  end

  def test_shogi_senses_respect_reading_restrictions
    restricted = entry(9, written: %w[歩], readings: %w[ふ ほ],
                          senses: [{ fields: %w[shogi], applies_to_readings: %w[ふ] }])

    assert_equal ['s-9-001'], Glossary.shogi_senses(restricted, term(ja: '歩', kana: 'ふ'))
    assert_empty Glossary.shogi_senses(restricted, term(ja: '歩', kana: 'ほ'))
  end

  def test_structure_accepts_a_good_glossary
    assert_empty Glossary.structure_problems(glossary(term(note: 'Фортеця.', jmdict_id: 1, senses: ['s-1-002'])))
  end

  def test_structure_reports_bad_terms
    problems = Glossary.structure_problems(glossary(
      term, term(romaji: 'x'), term(ja: '角', uk: ' Слон', category: 'chess', kana: 'kaku'),
      term(ja: '金', senses: ['s-1-001']), term(ja: '銀', jmdict_id: 3, senses: ['s-4-001']),
      term(ja: '桂', extra: 1), term(ja: '香', en: nil)
    ))

    assert_includes problems, 'term 2 (穴熊): duplicate of term 1'
    assert_includes problems, 'term 3 (角): uk has surrounding whitespace'
    assert_includes problems, 'term 3 (角): unknown category "chess"'
    assert_includes problems, 'term 3 (角): kana is not kana'
    assert_includes problems, 'term 4 (金): senses without jmdict_id'
    assert_includes problems, 'term 5 (銀): sense "s-4-001" is not s-3-NNN'
    assert_includes problems, 'term 6 (桂): unknown fields extra'
    assert_includes problems, 'term 7 (香): en is missing'
  end

  def test_structure_reports_the_header
    problems = Glossary.structure_problems({ 'domain' => 'chess', 'license' => 'MIT', 'terms' => {} })

    assert_equal ['unknown domain "chess"', 'license must be CC-BY-SA-4.0', 'terms must be an array'], problems
  end

  def test_structure_checks_categories_against_the_glossarys_domain
    joseki = term(ja: '定石', kana: 'じょうせき', romaji: 'jōseki', category: 'joseki', uk: 'Джьосекі', en: 'Joseki')
    go = { 'domain' => 'go', 'license' => 'CC-BY-SA-4.0', 'terms' => [joseki] }

    assert_empty Glossary.structure_problems(go)
    assert_equal ['term 1 (定石): unknown category "joseki"'], Glossary.structure_problems(glossary(joseki))
  end

  def test_resolve_links_the_senses_of_the_domains_field
    atari = entry(1_000_010, written: %w[当たり], readings: %w[あたり], senses: [[], %w[go], %w[mahj]])
    go = Glossary.resolve(term(ja: '当たり', kana: 'あたり'), [atari], 'go')
    mahjong = Glossary.resolve(term(ja: '当たり', kana: 'あたり'), [atari], 'mahj')

    assert_equal ['s-1000010-002'], go['senses']
    assert_equal ['s-1000010-003'], mahjong['senses']
  end

  def test_links_are_checked_against_jmdict
    good = term(jmdict_id: 1_254_550, senses: ['s-1254550-003'])
    stale = term(ja: '穴熊', jmdict_id: 1_254_550, senses: ['s-1254550-001'])
    missing = term(ja: '金', kana: 'きん', jmdict_id: 7)
    wrong = term(ja: '銀', kana: 'ぎん', jmdict_id: 1_254_550)
    problems = Glossary.link_problems_against(glossary(good, stale, missing, wrong), { '1254550' => anaguma })

    assert_equal ['穴熊: senses ["s-1254550-001"] should be ["s-1254550-003"]', '金: JMdict has no entry 7',
                  '銀: entry 1254550 has no form 銀【ぎん】'], problems
  end

  Finding = Struct.new(:token, :canonical, keyword_init: true)

  # Stands in for Yanagi::Audit: flags the Polivanov spellings it is given.
  class Scanner
    def initialize(spellings) = @spellings = spellings
    def scan_text(text, tier2:) = @spellings.filter_map { |bad, good| Finding.new(token: bad, canonical: good) if text.include?(bad) && !tier2 }
  end

  def test_spelling_problems_report_polivanov_and_skip_native_words
    scanner = Scanner.new('джосекі' => 'джьосекі', 'того' => 'тоґо')
    problems = Glossary.spelling_problems(glossary(term(uk: 'Того року', note: 'Джосекі дебюту')), scanner)

    assert_equal [], problems.grep(/того/i)
    assert_equal [], Glossary.spelling_problems(glossary(term), scanner)
    assert_equal ["穴熊: note has 'джосекі' (use 'джьосекі')"],
                 Glossary.spelling_problems(glossary(term(note: 'про джосекі')), scanner)
  end

  def test_dump_writes_one_term_per_line_and_round_trips
    data = glossary(term, term(ja: '金', jmdict_id: 1))
    text = Glossary.dump(data)

    assert_equal data, JSON.parse(text)
    assert_equal 2, text.lines.count { |line| line.start_with?('    {"ja"') }
  end
end

# The committed glossaries keep their shape (rake test runs in CI; the JMdict links are checked by
# rake glossaries:check, which needs the archive).
class CommittedGlossariesTest < Minitest::Test
  def test_every_glossary_is_well_formed
    paths = Dir[File.expand_path('../glossaries/*.json', __dir__)]

    refute_empty paths
    paths.each do |path|
      assert_empty Glossary.structure_problems(Glossary.load(path)), path
    end
  end
end
