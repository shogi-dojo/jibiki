# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require 'zlib'
require_relative '../lib/jmdict_cache'

class JmdictCacheTest < Minitest::Test
  # id => [spellings, readings]
  WORDS = {
    1_000_001 => [%w[学校], %w[がっこう]],
    1_000_002 => [%w[ＣＭ], %w[シー・エム シーエム]],
    1_000_003 => [[], %w[バースデー・ケーキ バースデーケーキ]],
    1_000_004 => [%w[雄弁は銀、沈黙は金], %w[ゆうべんはぎん、ちんもくはきん]],
    1_000_005 => [[], %w[ア？]],
    5_000_001 => [%w[京銀], %w[きょうぎん]]
  }.freeze

  def test_holds_latin_words_proverbs_and_names_under_a_plain_reading
    build do |db, count|
      rows = db.execute('SELECT id, written, reading, romaji FROM entries ORDER BY id')

      assert_equal [
        [1_000_001, '学校', 'がっこう', 'gakkou'],
        [1_000_002, 'ＣＭ', 'シーエム', 'shiiemu'],
        [1_000_003, 'バースデーケーキ', 'バースデーケーキ', 'baasudeekeeki'],
        [1_000_004, '雄弁は銀、沈黙は金', 'ゆうべんはぎん、ちんもくはきん', 'yuubenhaginchinmokuhakin'],
        [5_000_001, '京銀', 'きょうぎん', 'kyougin']
      ], rows
      assert_equal rows.size, count
      assert_equal [[1_000_002]], db.execute("SELECT id FROM keb_reb WHERE written = 'ＣＭ' AND reading = 'シー・エム'")
      assert JmdictCache.current?(db)
      assert_equal [%w[eng], '1000001'],
                   JSON.parse(db.get_first_value('SELECT entry_json FROM entries WHERE id = 1000001'))
                       .then { |e| [e['senses'].flat_map { |s| s['glosses'].map { |g| g['lang'] } }, e['ent_seq']] }
    end
  end

  def test_a_cache_from_before_a_romaji_change_is_out_of_date
    build do |db, _|
      db.execute("UPDATE meta SET value = '2' WHERE key = 'format'")
      refute JmdictCache.current?(db)
      db.execute("UPDATE meta SET value = '2-000000000000' WHERE key = 'format'")
      refute JmdictCache.current?(db)
    end
  end

  def test_a_failed_build_keeps_the_old_cache
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'cache.sqlite')
      File.write(path, 'old')
      archive = File.join(dir, 'broken.gz')
      File.write(archive, 'not gzip')

      capture_subprocess_io { assert_raises(StandardError) { JmdictCache.build(path:, archive:, workers: 2) } }
      assert_equal 'old', File.read(path)
    end
  end

  private

  def build
    Dir.mktmpdir do |dir|
      archive = File.join(dir, 'JMdict.xml.gz')
      Zlib::GzipWriter.open(archive) { |gz| gz.write(xml) }
      path = File.join(dir, 'cache.sqlite')
      count = JmdictCache.build(path:, archive:, workers: 2)
      db = SQLite3::Database.new(path)
      yield db, count
    ensure
      db&.close
    end
  end

  def xml
    entries = WORDS.map do |id, (spellings, readings)|
      forms = spellings.map { |k| "<k_ele>\n<keb>#{k}</keb>\n</k_ele>\n" } + readings.map { |r| "<r_ele>\n<reb>#{r}</reb>\n</r_ele>\n" }
      "<entry>\n<ent_seq>#{id}</ent_seq>\n#{forms.join}<sense>\n<gloss>word</gloss>\n</sense>\n</entry>\n"
    end
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<JMdict>\n#{entries.join}</JMdict>\n"
  end
end
