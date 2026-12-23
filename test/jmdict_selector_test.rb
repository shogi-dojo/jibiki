# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'minitest/autorun'
require 'open3'
require 'rbconfig'
require 'sqlite3'
require 'tmpdir'
require 'zlib'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/jmdict_cache'
require_relative '../lib/jmdict_selector'

class JmdictSelectorTest < Minitest::Test
  SELECT_SCRIPT = File.expand_path('../scripts/select_jmdict.rb', __dir__)
  Selector = BccwjBatch::JmdictSelector

  # --- tiers -----------------------------------------------------------------

  def test_priority_tags_come_first_then_warodai_then_the_rest
    assert_equal 1, tier(entry(priorities: %w[news1 nf12]), has_warodai: false)
    assert_equal 1, tier(entry(priorities: %w[spec2]), has_warodai: true)
    assert_equal 1, tier(entry(reading_priorities: %w[gai1]), has_warodai: false)
    assert_equal 2, tier(entry(priorities: %w[news2 nf30]), has_warodai: true)
    assert_equal 3, tier(entry, has_warodai: true)
    assert_equal 4, tier(entry, has_warodai: false)
  end

  def test_specialised_or_rare_only_entries_go_last
    assert_equal 5, tier(entry(senses: [sense(fields: %w[comp]), sense(fields: %w[med])]), has_warodai: true)
    assert_equal 5, tier(entry(senses: [sense(misc: %w[rare]), sense(fields: %w[law])]), has_warodai: false)
    # One everyday sense is enough to keep it in the main tiers.
    assert_equal 3, tier(entry(senses: [sense(fields: %w[comp]), sense]), has_warodai: true)
    # Priority tags outrank a field tag.
    assert_equal 1, tier(entry(priorities: %w[ichi1], senses: [sense(fields: %w[baseb])]), has_warodai: false)
  end

  def test_names_archaic_only_numerals_and_no_english_are_skipped
    assert_nil tier(entry(senses: [sense(pos: %w[n-pr])]), has_warodai: true)
    assert_nil tier(entry(senses: [sense(misc: %w[surname]), sense(misc: %w[place])]), has_warodai: true)
    assert_nil tier(entry(priorities: %w[news1], senses: [sense(misc: %w[arch]), sense(misc: %w[obs])]),
                    has_warodai: true)
    assert_nil tier(entry(senses: [sense(pos: %w[num]), sense]), has_warodai: true)
    assert_nil tier(entry(senses: [sense(pos: %w[unc])]), has_warodai: true)
    assert_nil tier(entry(senses: [sense(lang: 'dut')]), has_warodai: true)
  end

  def test_partly_archaic_and_gendered_language_entries_are_kept
    assert_equal 3, tier(entry(senses: [sense(misc: %w[arch]), sense]), has_warodai: true)
    assert_equal 3, tier(entry(senses: [sense(misc: %w[fem])]), has_warodai: true)
    assert_equal 4, tier(entry(senses: [sense(misc: %w[person]), sense]), has_warodai: false)
  end

  def test_sort_key_orders_priority_by_frequency_band_then_tag_count_then_id
    keys = {
      a: Selector.sort_key(1, entry(priorities: %w[news1 nf20]), 1_000_300),
      b: Selector.sort_key(1, entry(priorities: %w[news1 ichi1 nf05]), 1_000_200),
      c: Selector.sort_key(1, entry(priorities: %w[news1 nf05]), 1_000_100),
      d: Selector.sort_key(1, entry(priorities: %w[spec1]), 1_000_050),
      e: Selector.sort_key(2, entry(priorities: %w[news2 nf01]), 1_000_010),
      f: Selector.sort_key(3, entry, 1_000_001)
    }
    assert_equal %i[b c a d e f], keys.sort_by { |_, key| key }.map(&:first)
  end

  # --- selection over a cache -------------------------------------------------

  def test_select_ranks_the_whole_cache_skips_added_and_resumes_from_min_rank
    Dir.mktmpdir do |dir|
      entries_dir, jmdict_db, warodai_db = build_fixture(dir)
      selector = Selector.new(jmdict_db:, warodai_db:, entries_dir:)

      assert_equal %w[学校 先生 げんご あどけない 紙魚 定理], selector.ranked.map(&:written)
      assert_equal (1..6).to_a, selector.ranked.map(&:rank)

      rows = selector.select(source_url: 'sources/jmdict/JMdict.xml.gz', source_sha256: 'abc')
      # 先生 (rank 2) already has an entry; its rank is kept, not reused.
      assert_equal [[1, '学校'], [3, 'げんご'], [4, 'あどけない'], [6, '定理']],
                   rows.map { |r| [r['source_order'], r['written']] }

      first = rows.first
      assert_equal 'JMdict Priority', first['source_name']
      assert_equal 'jmdict-1000001', first['source_guid']
      assert_equal 'JMdict priority', first['source_tags']
      assert_equal File.join(entries_dir, '1000', '1000001-gakkou.org'), first['path']
      assert_equal 1, first['warodai_cards'].size
      assert_equal 'JMdict warodai', rows[1]['source_tags']
      assert_equal 1, rows[1]['warodai_cards'].size # kana-only card
      assert_empty rows[2]['warodai_cards']
      assert_equal 'JMdict other', rows[2]['source_tags']

      resumed = Selector.new(jmdict_db:, warodai_db:, entries_dir:, min_rank: 3, limit: 2)
                        .select(source_url: 'x', source_sha256: 'y')
      assert_equal %w[げんご あどけない], resumed.map { |r| r['written'] }

      # A range takes its last rank and nothing past it, however high the limit.
      ranged = Selector.new(jmdict_db:, warodai_db:, entries_dir:, min_rank: 2, max_rank: 4)
                       .select(source_url: 'x', source_sha256: 'y')
      assert_equal %w[げんご あどけない], ranged.map { |r| r['written'] }

      excluded = Selector.new(jmdict_db:, warodai_db:, entries_dir:, limit: 2, excluded_words: ['学校'])
                         .select(source_url: 'x', source_sha256: 'y')
      assert_equal %w[げんご あどけない], excluded.map { |r| r['written'] }
    ensure
      jmdict_db&.close
      warodai_db&.close
    end
  end

  # 紙魚 (rare) first, then the name 鈴木. 定理 (math) has a Warodai card, so it
  # stays in the priority pool and gets an example; the archaic 古語 has a
  # priority tag, so it is a common word and not a narrow one.
  def test_narrow_selects_specialised_words_then_names
    Dir.mktmpdir do |dir|
      entries_dir, jmdict_db, warodai_db = build_fixture(dir)
      rows = Selector.new(jmdict_db:, warodai_db:, entries_dir:, pool: :narrow).select(source_url: 'x', source_sha256: 'y')

      assert_equal %w[紙魚 鈴木], rows.map { |r| r['written'] }
      assert_equal ['JMdict marginal', 'JMdict name'], rows.map { |r| r['source_tags'] }
      assert_equal ['JMdict Narrow'], rows.map { |r| r['source_name'] }.uniq
    ensure
      jmdict_db&.close
      warodai_db&.close
    end
  end

  # --- common words ------------------------------------------------------------

  COMMON_XML = <<~XML
    <!DOCTYPE JMdict [<!ENTITY n "noun"><!ENTITY num "numeric">]>
    <JMdict>
    <entry>
    <ent_seq>1000101</ent_seq>
    <k_ele><keb>十二</keb><ke_pri>news1</ke_pri><ke_pri>nf01</ke_pri></k_ele>
    <r_ele><reb>じゅうに</reb></r_ele>
    <sense><pos>&num;</pos><gloss>twelve</gloss></sense>
    <sense><gloss xml:lang="ger">zwölf</gloss></sense>
    </entry>
    <entry>
    <ent_seq>1000102</ent_seq>
    <k_ele><keb>ＣＭ</keb></k_ele>
    <r_ele><reb>シー・エム</reb></r_ele>
    <r_ele><reb>シーエム</reb><re_pri>spec1</re_pri></r_ele>
    <sense><pos>&n;</pos><gloss>commercial</gloss></sense>
    </entry>
    <entry>
    <ent_seq>1000103</ent_seq>
    <r_ele><reb>デュオ</reb><re_pri>gai2</re_pri></r_ele>
    <sense><pos>&n;</pos><gloss>duo</gloss></sense>
    </entry>
    <entry>
    <ent_seq>1000104</ent_seq>
    <r_ele><reb>まれ</reb></r_ele>
    <sense><pos>&n;</pos><gloss>untagged</gloss></sense>
    </entry>
    <entry>
    <ent_seq>1000002</ent_seq>
    <r_ele><reb>せんせい</reb><re_pri>ichi1</re_pri></r_ele>
    <sense><pos>&n;</pos><gloss>already added</gloss></sense>
    </entry>
    </JMdict>
  XML

  def test_common_selects_every_tagged_word_without_an_entry
    Dir.mktmpdir do |dir|
      entries_dir, jmdict_db, warodai_db = build_fixture(dir)
      archive = File.join(dir, 'JMdict.xml.gz')
      Zlib::GzipWriter.open(archive) { |gz| gz.write(COMMON_XML) }
      rows = Selector.new(jmdict_db:, warodai_db:, entries_dir:, pool: :common, jmdict: DictionarySources::Jmdict.new(archive))
                     .select(source_url: 'x', source_sha256: 'y')

      assert_equal %w[十二 ＣＭ デュオ], rows.map { |r| r['written'] }
      assert_equal %w[1000101-juuni.org 1000102-shiiemu.org 1000103-dyuo.org], rows.map { |r| File.basename(r['path']) }
      assert_equal ['JMdict Common'], rows.map { |r| r['source_name'] }.uniq
      assert_equal %w[eng ger], rows.first['entry']['senses'].map { |s| s['glosses'].first['lang'] }
    ensure
      jmdict_db&.close
      warodai_db&.close
    end
  end

  def test_common_ids_lists_only_tagged_words_commonest_first
    db = SQLite3::Database.new(':memory:')
    db.execute('CREATE TABLE entries (id INTEGER, entry_json TEXT)')
    { 1 => %w[news1 nf20], 2 => [], 3 => %w[news2 nf25], 4 => %w[news1 nf02] }.each do |id, priorities|
      db.execute('INSERT INTO entries VALUES (?, ?)', [id, JSON.generate(entry(priorities:))])
    end

    assert_equal [4, 1, 3], Selector.common_ids(db)
  end

  def test_a_word_with_latin_letters_may_have_digits
    Dir.mktmpdir do |dir|
      entries_dir, jmdict_db, warodai_db = build_fixture(dir)
      jmdict_db.execute('INSERT INTO entries VALUES (?, ?, ?, ?, ?)',
                        [1_000_020, 'Ｅ２Ｅ', 'イーツーイー', '', JSON.generate(entry(written: 'Ｅ２Ｅ', reading: 'イーツーイー'))])
      words = Selector.new(jmdict_db:, warodai_db:, entries_dir:).select(source_url: 'x', source_sha256: 'y').map { |r| r['written'] }

      assert_includes words, 'Ｅ２Ｅ'
      refute_includes words, '４０'
    ensure
      jmdict_db&.close
      warodai_db&.close
    end
  end

  def test_cli_refuses_an_old_cache
    Dir.mktmpdir do |dir|
      entries_dir, jmdict_db, warodai_db = build_fixture(dir)
      jmdict_db.execute("DELETE FROM meta WHERE key = 'format'")
      [jmdict_db, warodai_db].each(&:close)
      _out, stderr, status = Open3.capture3(
        RbConfig.ruby, SELECT_SCRIPT, '--jmdict-cache', File.join(dir, 'jmdict.sqlite'),
        '--warodai-cache', File.join(dir, 'warodai.sqlite'), '--entries-dir', entries_dir, '--output', File.join(dir, 'out.json')
      )

      refute status.success?
      assert_includes stderr, 'scripts/build_jmdict_cache.rb'
    end
  end

  def test_cli_writes_candidate_rows
    Dir.mktmpdir do |dir|
      entries_dir, jmdict_db, warodai_db = build_fixture(dir)
      jmdict_db.close
      warodai_db.close
      out = File.join(dir, 'sources.json')
      stdout, stderr, status = Open3.capture3(
        RbConfig.ruby, SELECT_SCRIPT, '--jmdict-cache', File.join(dir, 'jmdict.sqlite'),
        '--warodai-cache', File.join(dir, 'warodai.sqlite'), '--entries-dir', entries_dir,
        '--min-rank', '2', '--limit', '3', '--output', out
      )
      assert status.success?, stderr
      assert_match(/Selected 3 candidates \(ranks 3\.\.6; 1 warodai, 1 other, 1 marginal\)/, stdout)
      rows = JSON.parse(File.read(out))
      assert_equal %w[げんご あどけない 定理], rows.map { |r| r['written'] }
      assert_equal 'sha-of-archive', rows.first['source_page_sha256']
      assert_equal 'sources/jmdict/JMdict.xml.gz', rows.first['source_url']
    end
  end

  private

  def tier(entry, has_warodai:) = Selector.tier(entry, has_warodai:)

  def sense(pos: %w[n], misc: [], fields: [], lang: 'eng')
    { 'parts_of_speech' => pos, 'miscellaneous' => misc, 'fields' => fields,
      'glosses' => [{ 'lang' => lang, 'text' => 'gloss' }] }
  end

  def entry(priorities: [], reading_priorities: [], senses: [sense], written: '語', reading: 'ご')
    {
      'written_forms' => [{ 'text' => written, 'priorities' => priorities }],
      'readings' => [{ 'text' => reading, 'priorities' => reading_priorities }],
      'senses' => senses
    }
  end

  # A cache in the shape of tmp/jmdict_cache.sqlite and tmp/warodai_cache.sqlite.
  def build_fixture(dir)
    entries_dir = File.join(dir, 'entries')
    FileUtils.mkdir_p(File.join(entries_dir, '1000'))
    File.write(File.join(entries_dir, '1000', '1000002-sensei.org'), '')

    jmdict_db = SQLite3::Database.new(File.join(dir, 'jmdict.sqlite'))
    jmdict_db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)')
    jmdict_db.execute("INSERT INTO meta VALUES ('sha256', 'sha-of-archive'), ('format', '#{JmdictCache.format_key}')")
    jmdict_db.execute('CREATE TABLE entries (id INTEGER PRIMARY KEY, written TEXT, reading TEXT, romaji TEXT, entry_json TEXT)')
    warodai_db = SQLite3::Database.new(File.join(dir, 'warodai.sqlite'))
    warodai_db.execute('CREATE TABLE cards (card_id TEXT PRIMARY KEY, polivanov TEXT, kana_raw TEXT, written_raw TEXT, body TEXT)')
    warodai_db.execute('CREATE TABLE forms (written TEXT, reading TEXT, card_id TEXT)')
    warodai_db.execute('CREATE TABLE kana_index (reading TEXT, card_id TEXT)')

    rows = [
      # id, written, reading, entry, warodai (:form, :kana or nil)
      [1_000_009, '定理', 'ていり', { senses: [sense(fields: %w[math])] }, :form],
      [1_000_008, '紙魚', 'しみ', { senses: [sense(misc: %w[rare])] }, nil],
      [1_000_007, 'あどけない', 'あどけない', {}, nil],
      [1_000_006, 'げんご', 'げんご', {}, :kana],
      [1_000_005, '鈴木', 'すずき', { senses: [sense(misc: %w[surname])] }, :form],
      [1_000_004, '四十', 'よんじゅう', { senses: [sense(pos: %w[num])] }, :form],
      [1_000_003, '４０', 'よんじゅう', { priorities: %w[news1] }, nil],
      [1_000_002, '先生', 'せんせい', { priorities: %w[ichi1 news1 nf02] }, :form],
      [1_000_001, '学校', 'がっこう', { priorities: %w[ichi1 news1 nf01] }, :form],
      [1_000_010, '古語', 'こご', { priorities: %w[news2], senses: [sense(misc: %w[arch])] }, :form]
    ]
    rows.each do |id, written, reading, opts, warodai|
      ent = entry(written:, reading:, **opts)
      ent['readings'] = [{ 'text' => reading, 'priorities' => [] }] unless written.match?(/\p{Han}|４/)
      ent['written_forms'] = [] unless written.match?(/\p{Han}|４/)
      jmdict_db.execute('INSERT INTO entries VALUES (?, ?, ?, ?, ?)', [id, written, reading, '', JSON.generate(ent)])
      card = "card-#{id}"
      case warodai
      when :form
        warodai_db.execute('INSERT INTO cards VALUES (?, ?, ?, ?, ?)', [card, '', reading, written, 'тест'])
        warodai_db.execute('INSERT INTO forms VALUES (?, ?, ?)', [written, reading, card])
      when :kana
        warodai_db.execute('INSERT INTO cards VALUES (?, ?, ?, ?, ?)', [card, '', reading, '', 'тест'])
        warodai_db.execute('INSERT INTO kana_index VALUES (?, ?)', [reading, card])
      end
    end
    [entries_dir, jmdict_db, warodai_db]
  end
end
