# frozen_string_literal: true

require 'json'
require 'minitest/autorun'
require 'stringio'
require_relative '../lib/entry_validator'
require_relative '../lib/org_entry/patch'

class EntryValidatorTextTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)
  AO = File.read(File.join(ROOT, 'entries/1381/1381380-ao.org'), encoding: 'UTF-8')

  def test_a_corpus_entry_validates_without_the_jmdict_archive
    assert_empty EntryValidator.validate_text(AO)
  end

  def test_reports_problems_in_the_text
    errors = EntryValidator.validate_text(AO.sub("- text :: синій колір\n", "- text :: синій колір \n"))

    assert(errors.any? { |error| error.include?('trailing whitespace') })
  end

  def test_rejects_replacement_characters
    line = AO.lines.find { |l| l.start_with?('- READING :: ') }
    errors = EntryValidator.validate_text(AO.sub(line, line.sub(/(.)(.)。/, "\\1\u{FFFD}\u{FFFD}。")))

    assert(errors.any? { |error| error.include?('U+FFFD replacement characters') }, errors.inspect)
  end

  def test_rejects_a_reading_that_does_not_spell_out_its_sentence
    line = AO.lines.find { |l| l.start_with?('- READING :: ') }
    errors = EntryValidator.validate_text(AO.sub(line, line.sub('。', 'ではなく。')))

    assert(errors.any? { |error| error.include?('does not spell out the JA sentence') }, errors.inspect)
  end

  def test_an_outdated_name_points_at_one_current_japanese_name
    mark = ->(name) { EntryValidator.validate_text(AO.sub(":LEARNER_PRIORITY: primary\n", ":LEARNER_PRIORITY: primary\n:SUPERSEDED_BY: #{name}\n")) }

    assert_empty mark.('キーウ')
    ['', 'Київ', '看護師 さん', '青'].each do |name|
      assert(mark.(name).any? { |error| error.include?('SUPERSEDED_BY') }, name.inspect)
    end
  end

  def test_rejects_an_example_without_its_text_and_blocks_outside_their_section
    empty = AO.sub(/^(\*\*\* ex-[^\n]*\n:PROPERTIES:\n.*?:END:\n)(?:- .*\n)+/m, '\\1')
    assert(EntryValidator.validate_text(empty).any? { |error| error.include?('has no JA, READING, UK') })

    loose = AO.sub("** Learner notes\n", '')
    assert(EntryValidator.validate_text(loose).any? { |error| error.include?("is outside 'Learner notes'") })

    gloss = "*** uk-s-1381380-001-099\n:PROPERTIES:\n:END:\n- text :: синява\n"
    misplaced = AO.sub("** Examples\n", "** Examples\n#{gloss}")
    assert(EntryValidator.validate_text(misplaced).any? { |error| error.include?("is outside 'Ukrainian glosses'") })
  end

  def test_rejects_a_space_the_sentence_does_not_have_in_its_reading
    line = AO.lines.find { |l| l.start_with?('- READING :: ') }
    errors = EntryValidator.validate_text(AO.sub(line, line.sub(/(.)。/, ' \\1。')))

    assert(errors.any? { |error| error.include?('READING has a space') }, errors.inspect)
  end

  def test_run_reports_json_and_fails_the_batch
    io = StringIO.new
    code = EntryValidator.run([File.join(ROOT, 'entries/does-not-exist.org')], io: io, json: true)
    report = JSON.parse(io.string)

    assert_equal 2, code
    assert_equal 1, report['failed_entries']
    assert_includes report['entries'].first['errors'].first, 'File does not exist'
  end

  def test_rejects_text_without_identity_headers
    assert_equal ['Missing JMDICT_ID or ROMAJI header'], EntryValidator.validate_text("* Forms\n")
  end

  def test_accepts_the_romaji_the_corpus_uses_in_file_names
    path = Dir[File.join(ROOT, 'entries/2843/2843595-*.org')].first
    skip 'entry 2843595 is not in the corpus' unless path

    text = File.read(path, encoding: 'UTF-8')
    refute_includes EntryValidator.validate_text(text), 'Missing JMDICT_ID or ROMAJI header'
  end

  def test_rejects_a_romaji_header_that_is_not_a_file_name
    assert_equal ['Missing JMDICT_ID or ROMAJI header'],
                 EntryValidator.validate_text(AO.sub('#+ROMAJI: ao', '#+ROMAJI: ../ao'))
  end

  # Typical web edits on a spread of real entries must not add validation
  # errors the entry did not already have.
  def test_patched_corpus_entries_stay_valid
    paths = Dir[File.join(ROOT, 'entries/*/*.org')].sort.each_slice(150).map(&:first)
    regressions = paths.filter_map do |path|
      text = File.read(path, encoding: 'UTF-8')
      patched = OrgEntry::Patch.apply(text, sample_ops(text), author: 'dojo:test', reviewer: 'dojo:mod',
                                                              date: '2026-11-08')
      added = EntryValidator.validate_text(patched) - EntryValidator.validate_text(text)
      "#{File.basename(path)}: #{added.first}" unless added.empty?
    end

    assert_empty regressions
  end

  private

  def sample_ops(text)
    sense = OrgEntry.parse(text).senses.first
    ops = [
      { 'op' => 'gloss.add', 'sense' => sense.id, 'values' => { 'text' => 'перевірка', 'qualifier' => 'тест' } },
      { 'op' => 'note.add', 'sense' => sense.id, 'values' => { 'uk' => 'Примітка.', 'level' => 'beginner' } }
    ]
    if (gloss = sense.ukrainian_glosses.first)
      ops << { 'op' => 'gloss.edit', 'id' => gloss.id, 'from' => OrgEntry::Patch.read(text, gloss.id).compact,
               'values' => { 'text' => "#{gloss.text} (уточнено)" } }
    end
    if (example = sense.examples.first)
      ops << { 'op' => 'example.edit', 'id' => example.id, 'from' => OrgEntry::Patch.read(text, example.id).compact,
               'values' => { 'en' => 'Checked.' } }
    end
    ops
  end
end
