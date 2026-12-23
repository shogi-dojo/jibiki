# frozen_string_literal: true

require 'fileutils'
require 'minitest/autorun'
require 'tmpdir'
require_relative '../lib/warodai_cache'

class WarodaiCacheTest < Minitest::Test
  CARDS = {
    '000-00-01' => "ミルII(миру)〔000-00-01〕\n0,1",
    '000-00-02' => "あう【会う･逢う】(ау)〔000-00-02〕\nодин\nдва",
    '000-00-03' => "ばちゃん, ばちゃんと(батян, батянто)〔000-00-03〕\nтри"
  }.freeze

  def test_forms_are_paired_with_readings_and_the_cards_are_kept
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, '000', '00'))
      CARDS.each { |id, text| File.write(File.join(dir, '000', '00', "#{id}.txt"), text) }
      path = File.join(dir, 'tmp', 'warodai.sqlite')
      WarodaiCache.build(path:, root: dir)

      assert_equal [%w[ミル ミル], %w[会う あう], %w[逢う あう], %w[ばちゃん ばちゃん], %w[ばちゃんと ばちゃんと]],
                   query(path, 'SELECT written, reading FROM forms ORDER BY rowid')
      assert_equal [['ミルII', nil, '0,1'], ['あう', '会う･逢う', "один\nдва"]],
                   query(path, 'SELECT kana_raw, written_raw, body FROM cards ORDER BY rowid LIMIT 2')

      warodai = DictionarySources::Warodai.new(dir)
      assert_equal warodai.cards_sha256, WarodaiCache.source_sha256(path)
      File.write(File.join(dir, '000', '00', '000-00-01.txt'), "ミルII(миру)〔000-00-01〕\n0,2")
      refute_equal warodai.cards_sha256, WarodaiCache.source_sha256(path)
    end
  end

  def test_a_missing_cache_or_one_without_meta_has_no_digest
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'old.sqlite')
      assert_nil WarodaiCache.source_sha256(path)
      SQLite3::Database.new(path) { |db| db.execute('CREATE TABLE cards (card_id TEXT)') }
      assert_nil WarodaiCache.source_sha256(path)
    end
  end

  private

  def query(path, sql)
    db = SQLite3::Database.new(path, readonly: true)
    db.execute(sql)
  ensure
    db&.close
  end
end
