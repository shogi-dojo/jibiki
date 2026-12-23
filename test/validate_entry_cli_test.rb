# frozen_string_literal: true

require 'fileutils'
require 'minitest/autorun'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'zlib'
require_relative '../scripts/validate_entry'

class ValidateEntryCliTest < Minitest::Test
  SCRIPT = File.expand_path('../scripts/validate_entry.rb', __dir__)
  RUBY = RbConfig.ruby

  def test_romanizes_small_e_after_i_for_ascii_entry_filenames
    assert_equal 'yesu', to_romaji('イェス')
    assert_equal 'yesu', to_romaji('いぇす')
    assert romaji_matches?('イェス', 'yesu')
    refute romaji_matches?('イェス', 'iesu')
    assert_equal 'iesu', to_romaji('イエス')
  end

  def test_validates_a_single_entry
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)

      _stdout, stderr, status = run_cli(jmdict, path)

      assert status.success?, stderr
    end
  end

  def test_validates_several_entries_in_one_invocation
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory, ent_seqs: %w[1381380 1381390])
      first = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      second = write_entry(directory, ent_seq: '1381390', jmdict: jmdict)

      stdout, stderr, status = run_cli(jmdict, first, second)

      assert status.success?, stderr
      assert_equal 2, stdout.scan('Validation PASSED').length
    end
  end

  def test_rejects_duplicate_jmdict_ids_across_files
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      first = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      second = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, romaji: 'aoi')

      stdout, _stderr, status = run_cli(jmdict, first, second)

      refute status.success?, 'two files must not claim the same JMDICT_ID'
      assert_includes stdout, 'Duplicate JMDICT_ID 1381380 across files'
      assert_includes stdout, first
      assert_includes stdout, second
    end
  end

  def test_one_bad_entry_fails_the_whole_batch
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory, ent_seqs: %w[1381380 1381390])
      good = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      bad = write_entry(directory, ent_seq: '1381390', jmdict: jmdict, fingerprint: 'deadbeef')

      stdout, _stderr, status = run_cli(jmdict, good, bad)

      refute status.success?, 'a tampered fingerprint must fail the batch'
      assert_equal 1, stdout.scan('Validation PASSED').length
      assert_includes stdout, 'Fingerprint mismatch'
    end
  end

  def test_rejects_unedited_example_placeholders
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        - JA :: 例
        - READING :: れい
        - UK :: Приклад.
        - EN :: Example.
        - FOCUS :: 例
      ORG

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'placeholder examples must not validate'
      assert_includes stdout, 'unedited JA placeholder'
      assert_includes stdout, 'unedited UK placeholder'
    end
  end

  def test_rejects_the_unedited_learner_note_stub
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        ** Learner notes
        *** note-s-1381380-001-001
        - UK :: Basic word.
        - LEVEL :: beginner
      ORG

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, 'unedited UK placeholder'
    end
  end

  def test_rejects_the_unedited_scaffolded_ukrainian_gloss
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        *** uk-s-1381380-001-002
        :PROPERTIES:
        :END:
        - text :: Приклад.
      ORG

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'a scaffolded uk gloss left unedited must not validate'
      assert_includes stdout, 'unedited text placeholder'
    end
  end

  def test_accepts_real_text_that_merely_contains_the_placeholder_word
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        - JA :: 例えば、青い空を見ました。
        - READING :: たとえば、あおいそらをみました。
        - UK :: Наприклад, я побачив блакитне небо.
        - EN :: For example, I saw a blue sky.
        - FOCUS :: 例文
      ORG

      _stdout, stderr, status = run_cli(jmdict, path)

      assert status.success?, "a real sentence containing 例 must validate: #{stderr}"
    end
  end

  def test_reports_an_entry_missing_from_jmdict
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '9999999', fingerprint: 'unused')

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, 'not found'
    end
  end

  def test_omitted_empty_section_passes
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)

      _stdout, stderr, status = run_cli(jmdict, path)

      assert status.success?, "an entry with no empty optional sections must validate: #{stderr}"
    end
  end

  def test_rejects_an_empty_section_that_should_be_omitted
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      content = File.read(path, encoding: Encoding::UTF_8)
      content = content.sub("*** Parts of speech\n- n\n", "*** Parts of speech\n- n\n*** Fields\n")
      File.write(path, content, encoding: Encoding::UTF_8)

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'an empty listed subsection must be rejected, not left empty'
      assert_includes stdout, "'Fields' is empty and must be omitted"
    end
  end

  def test_rejects_a_provenance_property_that_redundantly_repeats_the_file_default
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      content = File.read(path, encoding: Encoding::UTF_8)
      content = content.sub(':TRANSLATOR_ID: test', ":TRANSLATOR_ID: test\n:AUTHOR_ID: test")
      File.write(path, content, encoding: Encoding::UTF_8)

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'a property equal to the file default must be omitted, not repeated'
      assert_includes stdout, 'redundantly repeats the file default'
    end
  end

  def test_missing_examples_on_a_learner_priority_sense_fails
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      content = File.read(path, encoding: Encoding::UTF_8)
      content = content.sub(":SOURCE_FINGERPRINT: #{source_fingerprint(jmdict, '1381380')}\n:END:",
                             ":SOURCE_FINGERPRINT: #{source_fingerprint(jmdict, '1381380')}\n:LEARNER_PRIORITY: primary\n:END:")
      File.write(path, content, encoding: Encoding::UTF_8)

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'a LEARNER_PRIORITY primary sense with no examples must fail'
      assert_includes stdout, 'LEARNER_PRIORITY primary but has only 0 example(s)'
    end
  end

  def test_learner_priority_sense_with_graded_examples_passes
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        :PROPERTIES:
        :LEVEL: beginner
        :END:
        - JA :: 青い空。
        - READING :: あおいそら。
        - UK :: Синє небо.
        *** ex-1381380-001-002
        :PROPERTIES:
        :LEVEL: neutral
        :END:
        - JA :: 青い服を着ています。
        - READING :: あおいふくをきています。
        - UK :: Я ношу синій одяг.
        *** ex-1381380-001-003
        :PROPERTIES:
        :LEVEL: intermediate
        :END:
        - JA :: 彼は青いシャツがとても似合うと思います。
        - READING :: かれはあおいしゃつがとてもにあうとおもいます。
        - UK :: Мені здається, що йому дуже личить синя сорочка.
      ORG
      content = File.read(path, encoding: Encoding::UTF_8)
      content = content.sub(":SOURCE_FINGERPRINT: #{source_fingerprint(jmdict, '1381380')}\n:END:",
                             ":SOURCE_FINGERPRINT: #{source_fingerprint(jmdict, '1381380')}\n:LEARNER_PRIORITY: primary\n:END:")
      File.write(path, content, encoding: Encoding::UTF_8)

      _stdout, stderr, status = run_cli(jmdict, path)

      assert status.success?, "a LEARNER_PRIORITY primary sense with 3 graded examples must pass: #{stderr}"
    end
  end

  def test_core_entry_passes_with_one_example_on_its_primary_sense
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_primary_entry(directory, jmdict, profile: 'core', examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        :PROPERTIES:
        :LEVEL: beginner
        :END:
        - JA :: 青い空。
        - READING :: あおいそら。
        - UK :: Синє небо.
      ORG

      _stdout, stderr, status = run_cli(jmdict, path)

      assert status.success?, "a core entry needs only one example on its primary sense: #{stderr}"
    end
  end

  def test_core_entry_without_an_example_on_its_primary_sense_fails
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_primary_entry(directory, jmdict, profile: 'core')

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'a core primary sense still needs one example'
      assert_includes stdout, 'a core entry needs at least 1'
    end
  end

  def test_core_entry_without_a_primary_sense_must_be_a_narrow_term
    entry = lambda do |fields, priorities = ''|
      <<~ORG.lines
        #{priorities}* Sense s-1-001
        ** JMdict metadata
        *** Parts of speech
        - n
        #{fields}** English glosses
        - content handler
        * Sense s-1-002
        ** JMdict metadata
        *** Parts of speech
        ** English glosses
        *** en-s-1-002-001
        :PROPERTIES:
        :LANG: ger
        :END:
        - text :: Inhalt
      ORG
        .map(&:chomp)
    end

    assert EntryValidator.narrow_term?(entry.("*** Fields\n- comp\n"))
    assert EntryValidator.narrow_term?(entry.("*** Miscellaneous and register\n- arch\n"))
    assert EntryValidator.narrow_term?(entry.("*** Miscellaneous and register\n- place\n"))
    refute EntryValidator.narrow_term?(entry.(''))
    refute EntryValidator.narrow_term?(entry.("*** Fields\n- food\n"))
    refute EntryValidator.narrow_term?(entry.("*** Miscellaneous and register\n- col\n"))
    refute EntryValidator.narrow_term?(entry.("*** Fields\n- comp\n", "*** Priorities\n- spec1\n"))
  end

  def test_everyday_core_entry_without_a_primary_sense_fails
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      File.write(path, File.read(path).sub('#+QUALITY_PROFILE: learner', '#+QUALITY_PROFILE: core'))

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'an everyday word needs its example'
      assert_includes stdout, 'only narrow terms'
    end
  end

  def test_learner_entry_with_one_example_on_its_primary_sense_fails
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_primary_entry(directory, jmdict, profile: 'learner', examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        :PROPERTIES:
        :LEVEL: beginner
        :END:
        - JA :: 青い空。
        - READING :: あおいそら。
        - UK :: Синє небо.
      ORG

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?, 'a learner primary sense still needs the graded three'
      assert_includes stdout, 'has only 1 example(s); at least 3 are required'
    end
  end

  def test_non_priority_sense_without_examples_passes
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)

      _stdout, stderr, status = run_cli(jmdict, path)

      assert status.success?, "a sense without LEARNER_PRIORITY must not require examples: #{stderr}"
    end
  end

  def test_rejects_cyrillic_in_focus
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        :PROPERTIES:
        :LEVEL: beginner
        :END:
        - JA :: 青い空。
        - READING :: あおいそら。
        - UK :: Синє небо.
        - FOCUS :: 青い (синій)
      ORG

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, 'contains Cyrillic text in a Japanese field'
    end
  end

  def test_rejects_cyrillic_touching_japanese_text
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      clean = File.read(path, encoding: 'UTF-8')
      { '舌なмずり' => 'なм', 'про投球' => 'о投', 'про 投球' => nil, '«青い»、青い-форма' => nil }.each do |note, pair|
        File.write(path, "#{clean.chomp}\n# #{note}\n", encoding: 'UTF-8')
        stdout, = run_cli(jmdict, path)
        message = 'has a Cyrillic letter touching Japanese text'
        pair ? assert_includes(stdout, "#{message}: #{pair}") : refute_includes(stdout, message)
      end
    end
  end

  def test_rejects_kanji_in_reading
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples: <<~ORG)
        ** Examples
        *** ex-1381380-001-001
        :PROPERTIES:
        :LEVEL: beginner
        :END:
        - JA :: 青い空。
        - READING :: 青[あお]い空。
        - UK :: Синє небо.
      ORG

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, 'READING contains kanji'
    end
  end

  def test_rejects_empty_ukrainian_gloss_text
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      content = File.read(path, encoding: Encoding::UTF_8).gsub('- text :: синій', '- text ::')
      File.write(path, content, encoding: Encoding::UTF_8)

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, "has an empty 'text' field"
    end
  end

  def test_rejects_romaji_mismatch
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, romaji: 'aka')

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, "ROMAJI 'aka' does not match PRIMARY_READING 'あお'"
    end
  end

  def test_accepts_romaji_particle_exceptions
    assert romaji_matches?('では', 'dewa')
    assert romaji_matches?('それでは', 'soredewa')
    assert romaji_matches?('あるいは', 'aruiwa')
    assert romaji_matches?('ジェットき', 'jettoki')
  end

  def test_rejects_unrecognised_jmdict_sha256
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, sha256: 'deadbeef' * 8)

      stdout, _stderr, status = run_cli(jmdict, path)

      refute status.success?
      assert_includes stdout, 'not a recognised JMdict archive hash'
    end
  end

  # The archive on disk is only ever the newest JMdict generation, so every
  # older hash the corpus still carries has to be accepted on the strength of
  # KNOWN_JMDICT_SHA256S alone. This is the case CI hits after EDRDG rotates
  # the download out from under already-merged entries.
  def test_index_and_archive_scan_give_identical_reports
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory, ent_seqs: %w[1381380 1381390])
      good = write_entry(directory, ent_seq: '1381380', jmdict: jmdict)
      bad = write_entry(directory, ent_seq: '1381390', jmdict: jmdict, fingerprint: 'f' * 64)
      missing = write_entry(directory, ent_seq: '1381400', jmdict: jmdict, fingerprint: 'a' * 64)
      scanned = run_cli(jmdict, good, bad, missing)

      DictionarySources::Jmdict.new(jmdict).write_index(cache_root: File.join(directory, 'cache'), workers: 2)
      indexed = run_cli(jmdict, good, bad, missing)

      assert_equal scanned[0], indexed[0]
      assert_equal scanned[2].exitstatus, indexed[2].exitstatus
      assert_includes indexed[0], 'Fingerprint mismatch for s-1381390-001'
    end
  end

  def test_accepts_known_archive_hashes_that_are_not_the_archive_on_disk
    Dir.mktmpdir do |directory|
      jmdict = build_jmdict(directory)
      refute_includes KNOWN_JMDICT_SHA256S, Digest::SHA256.file(jmdict).hexdigest

      KNOWN_JMDICT_SHA256S.each do |sha256|
        path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, sha256: sha256)

        _stdout, stderr, status = run_cli(jmdict, path)

        assert status.success?, "#{sha256} was rejected: #{stderr}"
      end
    end
  end

  private

  # The cache sits beside the fixture archive so runs never touch tmp/cache.
  def run_cli(jmdict, *paths)
    environment = { 'JMDICT_PATH' => jmdict, 'JIBIKI_CACHE_DIR' => File.join(File.dirname(jmdict), 'cache') }
    Open3.capture3(environment, RUBY, SCRIPT, *paths)
  end

  def build_jmdict(directory, ent_seqs: %w[1381380])
    path = File.join(directory, 'JMdict.xml.gz')
    entries = ent_seqs.map do |ent_seq|
      <<~XML
        <entry>
        <ent_seq>#{ent_seq}</ent_seq>
        <k_ele><keb>青</keb></k_ele>
        <r_ele><reb>あお</reb></r_ele>
        <sense><pos>&n;</pos><gloss>blue</gloss></sense>
        </entry>
      XML
    end.join
    xml = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE JMdict [
      <!ENTITY n "noun (common) (futsuumeishi)">
      ]>
      <JMdict>
      #{entries}</JMdict>
    XML
    Zlib::GzipWriter.open(path) { |gzip| gzip.write(xml) }
    path
  end

  # Mirrors the on-disk layout the validator enforces: entries/<id[0,4]>/<id>-<romaji>.org
  def write_primary_entry(directory, jmdict, profile:, examples: nil)
    path = write_entry(directory, ent_seq: '1381380', jmdict: jmdict, examples:)
    fingerprint = ":SOURCE_FINGERPRINT: #{source_fingerprint(jmdict, '1381380')}\n"
    content = File.read(path, encoding: Encoding::UTF_8)
                  .sub("#{fingerprint}:END:", "#{fingerprint}:LEARNER_PRIORITY: primary\n:END:")
                  .sub('#+QUALITY_PROFILE: learner', "#+QUALITY_PROFILE: #{profile}")
    File.write(path, content, encoding: Encoding::UTF_8)
    path
  end

  def write_entry(directory, ent_seq:, jmdict: nil, fingerprint: nil, examples: nil, romaji: 'ao', sha256: nil)
    fingerprint ||= source_fingerprint(jmdict, ent_seq)
    sha256 ||= (jmdict ? Digest::SHA256.file(jmdict).hexdigest : '62f5fd402cfbff619e592e11b16276fa8cdb7c7524126194e9000af6019dfcf5')
    path = File.join(directory, 'entries', ent_seq[0, 4], "#{ent_seq}-#{romaji}.org")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, entry_body(ent_seq:, fingerprint:, examples:, romaji:, sha256:), encoding: Encoding::UTF_8)
    path
  end

  # Reads the fingerprint back out of the archive under test, so the fixture
  # always agrees with whatever the parser currently produces.
  def source_fingerprint(jmdict_path, ent_seq)
    lib = File.expand_path('../lib', __dir__)
    $LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
    require 'dictionary_sources/jmdict'
    entry = DictionarySources::Jmdict.new(jmdict_path).lookup(ent_seq: ent_seq).first
    entry && entry[:senses].first[:source_fingerprint]
  end

  def entry_body(ent_seq:, fingerprint:, examples: nil, romaji: 'ao', sha256: '62f5fd402cfbff619e592e11b16276fa8cdb7c7524126194e9000af6019dfcf5')
    body = <<~ORG
      #+TITLE: 青
      #+JMDICT_ID: #{ent_seq}
      #+SCHEMA_VERSION: 2
      #+PRIMARY_READING: あお
      #+ROMAJI: #{romaji}
      #+ENTRY_STATUS: draft
      #+QUALITY_PROFILE: learner
      #+JMDICT_SOURCE_SHA256: #{sha256}
      #+CREATED_AT: 2026-07-17
      #+DEFAULT_AUTHOR_ID: test
      #+DEFAULT_LICENSE: CC-BY-SA-4.0
      #+DEFAULT_SOURCE_TYPE: original
      #+DEFAULT_STATUS: draft

      * Forms
      ** Written form wf-#{ent_seq}-001
      :PROPERTIES:
      :TEXT: 青
      :END:
      ** Reading rd-#{ent_seq}-001
      :PROPERTIES:
      :TEXT: あお
      :NO_KANJI: false
      :END:
      *** Applies to written forms
      - *

      * Sense s-#{ent_seq}-001
      :PROPERTIES:
      :SOURCE_SENSE_INDEX: 1
      :SOURCE_FINGERPRINT: #{fingerprint}
      :END:
      ** JMdict metadata
      *** Parts of speech
      - n
      ** English glosses
      - blue
      ** Ukrainian glosses
      *** uk-s-#{ent_seq}-001-001
      :PROPERTIES:
      :TRANSLATOR_ID: test
      :TRANSLATED_AT: 2026-07-17
      :REVIEWER_ID:
      :REVIEWED_AT:
      :END:
      - text :: синій
    ORG
    examples ? "#{body}#{examples}" : body
  end
end
