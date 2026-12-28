# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/org_entry"

class OrgEntryTest < Minitest::Test
  def test_rejects_an_unknown_top_level_heading
    error = assert_raises(OrgEntry::ParseError) do
      OrgEntry::Entry.new(OrgEntry::Document.parse("* Bogus section\n"))
    end

    assert_equal 1, error.line_number
    assert_includes error.message, "Unknown top-level heading 'Bogus section'"
  end

  def test_rejects_an_unknown_forms_child_heading
    error = assert_raises(OrgEntry::ParseError) do
      OrgEntry::Entry.new(OrgEntry::Document.parse("* Forms\n** Bogus form\n"))
    end

    assert_equal 2, error.line_number
    assert_includes error.message, "Unknown Forms child heading 'Bogus form'"
  end

  def test_rejects_an_unknown_sense_subsection
    error = assert_raises(OrgEntry::ParseError) do
      content = "* Sense s-1-001\n** Bogus subsection\n"
      OrgEntry::Entry.new(OrgEntry::Document.parse(content))
    end

    assert_equal 2, error.line_number
    assert_includes error.message, "Unknown sense subsection 'Bogus subsection'"
  end

  def test_load_from_heredoc
    content = <<~ORG
      #+TITLE: 彼処
      #+JMDICT_ID: 1000320
      #+SCHEMA_VERSION: 2
      #+PRIMARY_READING: あそこ
      #+ROMAJI: asoko
      #+ENTRY_STATUS: reviewed
      #+QUALITY_PROFILE: learner
      #+JMDICT_SOURCE_SHA256: 08cfdf99863a0859570db7f7e0c8ab49dce8dea1fd090c3b99464fc12d20c81e
      #+CREATED_AT: 2026-07-17
      #+DEFAULT_AUTHOR_ID: antigravity
      #+DEFAULT_LICENSE: CC-BY-SA-4.0
      #+DEFAULT_SOURCE_TYPE: original
      #+DEFAULT_STATUS: reviewed

      * Forms
      ** Written form wf-1000320-001
      :PROPERTIES:
      :TEXT: 彼処
      :END:
      *** Information
      - rK
      ** Reading rd-1000320-001
      :PROPERTIES:
      :TEXT: あそこ
      :NO_KANJI: false
      :END:
      *** Applies to written forms
      - *
      *** Priorities
      - ichi1
      * Sense s-1000320-001
      :PROPERTIES:
      :SOURCE_SENSE_INDEX: 1
      :SOURCE_FINGERPRINT: 2329ffc1ac38e601148cd757a2fa0de10b12b37594f0e379b19d9d08868b96e8
      :LEARNER_PRIORITY: primary
      :END:
      ** Applies to forms
      *** Written forms
      - *
      *** Readings
      - あそこ
      ** JMdict metadata
      *** Parts of speech
      - pn
      ** English glosses
      - there
      - over there
      ** Ukrainian glosses
      *** uk-s-1000320-001-001
      :PROPERTIES:
      :END:
      - text :: там
      - qualifier :: neutral
      ** Russian reference
      - 12 :: : {～に} (уст.) там
      ** Learner notes
      *** note-s-1000320-001-001
      :PROPERTIES:
      :END:
      - UK :: Вказівний займенник.
      ** Examples
      *** ex-1000320-001-001
      :PROPERTIES:
      :LEVEL: beginner
      :REGISTER: neutral
      :END:
      - JA :: あそこは病院です。
      - READING :: あそこはびょういんです。
      - UK :: Там знаходиться лікарня.
    ORG

    doc = OrgEntry::Document.parse(content)
    entry = OrgEntry::Entry.new(doc)

    assert_equal 1_000_320, entry.jmdict_id
    assert_equal "彼処", entry.title
    assert_equal "asoko", entry.romaji
    assert_equal "reviewed", entry.entry_status

    # Forms
    assert_equal 1, entry.written_forms.length
    assert_equal "wf-1000320-001", entry.written_forms[0].id
    assert_equal "彼処", entry.written_forms[0].text
    assert_equal ["rK"], entry.written_forms[0].information

    assert_equal 1, entry.readings.length
    assert_equal "rd-1000320-001", entry.readings[0].id
    assert_equal "あそこ", entry.readings[0].text
    assert_equal ["*"], entry.readings[0].applies_to_written_forms
    assert_equal ["ichi1"], entry.readings[0].priorities

    # Senses
    assert_equal 1, entry.senses.length
    sense = entry.senses[0]
    assert_equal "s-1000320-001", sense.id
    assert_equal 1, sense.source_sense_index
    assert_equal "primary", sense.learner_priority
    assert_equal ["*"], sense.applies_to_written
    assert_equal ["あそこ"], sense.applies_to_readings
    assert_equal ["pn"], sense.parts_of_speech

    # English glosses
    assert_equal 2, sense.english_glosses.length
    assert_equal "there", sense.english_glosses[0].text
    assert_equal "over there", sense.english_glosses[1].text

    # Ukrainian glosses & Defaults resolution
    assert_equal 1, sense.ukrainian_glosses.length
    uk = sense.ukrainian_glosses[0]
    assert_equal "uk-s-1000320-001-001", uk.id
    assert_equal "там", uk.text
    assert_equal "neutral", uk.qualifier
    assert_equal "reviewed", uk.status # Inherited from file default
    assert_equal "antigravity", uk.translator_id # Inherited
    assert_equal "2026-07-17", uk.translated_at # Inherited
    assert_equal "original", uk.source_type # Inherited
    assert_equal "CC-BY-SA-4.0", uk.license # Inherited

    # Russian references
    assert_equal 1, sense.russian_references.length
    assert_equal 12, sense.russian_references[0].source_sense_index
    assert_equal ": {～に} (уст.) там", sense.russian_references[0].text

    # Learner notes
    assert_equal 1, sense.learner_notes.length
    note = sense.learner_notes[0]
    assert_equal "Вказівний займенник.", note.uk
    assert_equal "reviewed", note.status # Inherited
    assert_equal "antigravity", note.author_id # Inherited

    # Examples
    assert_equal 1, sense.examples.length
    ex = sense.examples[0]
    assert_equal "あそこは病院です。", ex.ja
    assert_equal "あそこはびょういんです。", ex.reading
    assert_equal "Там знаходиться лікарня.", ex.uk
    assert_equal "beginner", ex.level
    assert_equal "neutral", ex.register
  end

  def test_recovers_all_supported_ukrainian_content_shapes
    content = <<~ORG
      #+TITLE: 試験
      #+JMDICT_ID: 9999990
      #+SCHEMA_VERSION: 2
      #+PRIMARY_READING: しけん
      #+ROMAJI: shiken
      #+ENTRY_STATUS: draft
      #+QUALITY_PROFILE: enriched
      #+JMDICT_SOURCE_SHA256: 62f5fd402cfbff619e592e11b16276fa8cdb7c7524126194e9000af6019dfcf5
      #+CREATED_AT: 2026-08-18
      #+DEFAULT_AUTHOR_ID: tester
      #+DEFAULT_LICENSE: CC-BY-SA-4.0
      #+DEFAULT_SOURCE_TYPE: original
      #+DEFAULT_STATUS: draft

      * Forms
      ** Written form wf-9999990-001
      :PROPERTIES:
      :TEXT: 試験
      :END:
      ** Reading rd-9999990-001
      :PROPERTIES:
      :TEXT: しけん
      :NO_KANJI: false
      :END:
      *** Applies to written forms
      - *
      * Sense s-9999990-001
      :PROPERTIES:
      :SOURCE_SENSE_INDEX: 1
      :SOURCE_FINGERPRINT: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
      :END:
      ** English glosses
      - test
      ** Ukrainian glosses
      - випробування
      *** uk-s-9999990-001-001
      :PROPERTIES:
      :END:
      - перевірка
      *** note-s-9999990-001-001
      :PROPERTIES:
      :END:
      - UK :: Вкладена примітка.
      ** Russian reference
      - 2 :: тест
      *** ln-9999990-001-001
      - UK :: Застаріла вкладена примітка.
      ** Constructions and derivatives
      *** con-s-9999990-001-001
      :PROPERTIES:
      :END:
      - RELATION :: derivative
      - TARGET :: 試験場
      - TARGET_ID :: 123
      - READING :: しけんじょう
      - UK :: екзаменаційний майданчик
      ** Related words
      *** rel-s-9999990-001-001
      :PROPERTIES:
      :END:
      - RELATION :: contrast
      - TARGET :: 実験
      - TARGET_ID :: 456
      - READING :: じっけん
      - UK :: експеримент
      - UK_CONTEXT :: у науковому контексті
      - NOTE :: Не плутати зі 試験.

      * Pronunciation
      ** Accent accent-rd-9999990-001-001
      :PROPERTIES:
      :TARGET_ID: rd-9999990-001
      :PATTERN: heiban
      :MORA_PATTERN: LHHH
      :STATUS: imported
      :END:
      - reading :: しけん
      - explanation-uk :: Акцентна примітка.

      * Media
      ** Audio audio-rd-9999990-001-001
      :PROPERTIES:
      :TARGET_TYPE: reading
      :TARGET_ID: rd-9999990-001
      :RECORDING_TYPE: tts
      :END:
      - text :: 試験
      - reading :: しけん
      - learner-note-uk :: Медіапримітка.
    ORG

    entry = OrgEntry.parse(content)
    sense = entry.senses.first

    assert_equal %w[випробування перевірка], sense.ukrainian_glosses.map(&:text)
    assert_equal %w[uk-s-9999990-001-002 uk-s-9999990-001-001], sense.ukrainian_glosses.map(&:id)
    assert sense.ukrainian_glosses.all? { |gloss| gloss.translator_id == "tester" }
    assert_equal ["Вкладена примітка.", "Застаріла вкладена примітка."], sense.learner_notes.map(&:uk)

    construction = sense.constructions.first
    assert_equal "しけんじょう", construction.reading
    assert_equal "екзаменаційний майданчик", construction.uk

    related = sense.related_words.first
    assert_equal "じっけん", related.reading
    assert_equal "експеримент", related.uk
    assert_equal "у науковому контексті", related.uk_context
    assert_equal "Не плутати зі 試験.", related.note

    assert_equal "Акцентна примітка.", entry.pronunciations.first.explanation_uk
    assert_equal "Медіапримітка.", entry.media.first.learner_note_uk
  end
end
