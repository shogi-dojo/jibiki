# frozen_string_literal: true

require 'fileutils'
require 'minitest/autorun'
require 'open3'
require 'rbconfig'
require 'tmpdir'

class ImportKanjiumAccentsCliTest < Minitest::Test
  SCRIPT = File.expand_path('../scripts/import_kanjium_accents.rb', __dir__)
  ENTRY = <<~ORG
    #+TITLE: 日本語
    #+JMDICT_ID: 1464530

    * Forms
    ** Written form wf-1464530-001
    :PROPERTIES:
    :TEXT: 日本語
    :END:
    ** Reading rd-1464530-001
    :PROPERTIES:
    :TEXT: にほんご
    :NO_KANJI: false
    :END:
    *** Applies to written forms
    - *

    * Sense s-1464530-001
    ** Ukrainian glosses
    - uk-text :: японська мова
  ORG

  def test_refuses_an_unpinned_accents_file
    in_repo("日本語\tにほんご\t0\n") do |root, accents|
      _out, err, status = run_cli(root, accents)
      refute status.success?
      assert_includes err, 'expected 8bd0dd12'
    end
  end

  def test_imports_then_reports_nothing_left_to_change
    in_repo("日本語\tにほんご\t0\n川\tかわ\t2\n") do |root, accents|
      out, err, status = run_cli(root, accents, '--allow-unpinned')
      assert status.success?, err
      assert_includes out, 'matched    1'
      assert_includes out, 'unmatched  1'
      assert_includes File.read(entry_path(root)), ":PATTERN: heiban\n:MORA_PATTERN: LHHH\n"

      out, err, status = run_cli(root, accents, '--allow-unpinned', '--check', date: '2030-01-01')
      assert status.success?, err
      assert_includes out, 'would change: 0'
    end
  end

  def test_a_new_homophone_does_not_take_a_kana_word_its_accent
    in_repo("ナノ\t\t1\n") do |root, accents|
      kana = File.join(root, 'entries', '1464', '1464531-nano.org')
      File.write(kana, kana_entry('1464531', 'ナノ'))
      assert run_cli(root, accents, '--allow-unpinned').last.success?
      with_accent = File.read(kana)
      assert_includes with_accent, ':DROP_AFTER: 1'

      homophone = File.join(root, 'entries', '1464', '1464532-nano.org')
      File.write(homophone, kana_entry('1464532', 'なの'))
      out, err, status = run_cli(root, accents, '--allow-unpinned')
      assert status.success?, err
      assert_includes out, 'ambiguous  1'
      assert_equal with_accent, File.read(kana)
      refute_includes File.read(homophone), '* Pronunciation'
    end
  end

  private

  def kana_entry(id, reading)
    ENTRY.gsub('1464530', id).sub(/^\*\* Written form.*?:END:\n/m, '').sub('にほんご', reading).sub(/^\*\*\* Applies.*?- \*\n/m, '')
  end

  def run_cli(root, accents, *extra, date: '2026-11-19')
    Open3.capture3(RbConfig.ruby, SCRIPT, '--root', root, '--accents', accents, '--date', date, *extra)
  end

  def entry_path(root) = File.join(root, 'entries', '1464', '1464530-nihongo.org')

  def in_repo(accents_text)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.dirname(entry_path(root)))
      File.write(entry_path(root), ENTRY)
      accents = File.join(root, 'accents.txt')
      File.write(accents, accents_text)
      yield root, accents
    end
  end
end
