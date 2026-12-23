# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/bccwj_batch'
require_relative '../lib/authoring/item_check'
require_relative '../lib/authoring/reply_parser'
require_relative 'support/authoring_rows'

class AuthoringItemCheckTest < Minitest::Test
  def setup
    @row = AuthoringRows.ao
    @renderer = BccwjBatch::Renderer.new(sources: [@row], sha256: EntryValidator::KNOWN_JMDICT_SHA256S.first,
                                         created_at: '2026-11-28')
  end

  def good_data
    data = Authoring::ReplyParser.parse(AuthoringRows.ao_reply, { '1' => @row }).payload.fetch('1')
    readings = %w[あおになりました。 しんごうがあおにかわったのでわたった。 あおいろのひょうしきがめじるしとしてせっちされている。]
    data['examples'].each_with_index { |ex, i| ex[1] = readings[i] }
    data
  end

  def test_passing_item_has_no_failures
    assert_equal({}, Authoring::ItemCheck.run(@renderer, { '1' => [@row, good_data] }))
  end

  def test_failures_are_reported_per_item
    long_note = good_data.tap { |d| d['senses'][0][1] = 'д' * 250 }
    bad_reading = good_data.tap { |d| d['examples'][1][1] = 'しんごうがきいろになった。' }
    wrong_focus = good_data.tap { |d| d['examples'][0][3] = '赤' }

    failures = Authoring::ItemCheck.run(@renderer, {
                                          '1' => [@row, good_data], '2' => [@row, long_note], '3' => [@row, bad_reading],
                                          '4' => [@row, wrong_focus]
                                        })

    assert_equal %w[2 3 4], failures.keys
    assert_includes failures['2'], 'G1 note is 250 characters (max 200)'
    assert(failures['3'].any? { |m| m.include?('reading') || m.include?('READING') }, failures['3'].inspect)
    assert(failures['4'].any? { |m| m.include?("Focus '赤' absent") }, failures['4'].inspect)
  end

  def test_style_slips_the_disk_gates_miss
    data = good_data
    data['examples'][0][2] = 'Загорілося зелене。'
    data['senses'][1][0] = 'зелене світло; позапланový'
    data['examples'][1][1] = 'しんごうが あおに かわったので わたった。'
    data['senses'][0][0] = 'синій; зоπαлу'

    messages = Authoring::ItemCheck.check(@renderer, @row, data)

    assert_includes messages, 'Japanese punctuation in Ukrainian text: Загорілося зелене。'
    assert_includes messages, 'foreign letters inside a Cyrillic word: зелене світло; позапланový'
    assert_includes messages, 'foreign letters inside a Cyrillic word: синій; зоπαлу'
    assert_includes messages, 'reading has spaces: 信号が青に変わったので渡った。'
  end

  def test_corrupted_reading_fails_the_item_so_it_is_retried
    data = good_data
    data['examples'][1][1] = "しんごうがあおにかわったのでわ\u{FFFD}\u{FFFD}た。"

    failures = Authoring::ItemCheck.run(@renderer, { '1' => [@row, data] })

    assert(failures.fetch('1').any? { |m| m.include?('U+FFFD') }, failures.inspect)
  end

  def test_yanagi_findings_fail_the_item
    finding = Yanagi::Audit::Finding.new(token: 'Сіндзюку', canonical: 'Шінджюку', tier: 1, approved: true)
    scanner = Object.new
    scanner.define_singleton_method(:scan_text) { |_text, tier2:| tier2 ? [] : [finding] }
    failures = Authoring::ItemCheck.run(@renderer, { '1' => [@row, good_data] }, scanner:)

    assert_equal({ '1' => ["Polivanov spelling 'Сіндзюку' (use 'Шінджюку')"] }, failures)
  end

  def test_one_example_renderer_writes_a_core_entry_that_passes
    renderer = BccwjBatch::Renderer.new(sources: [@row], sha256: EntryValidator::KNOWN_JMDICT_SHA256S.first,
                                        created_at: '2026-11-28', examples: 1)
    data = good_data.tap { |d| d['examples'] = d['examples'].first(1) }

    assert_equal({}, Authoring::ItemCheck.run(renderer, { '1' => [@row, data] }))
    text = renderer.render_text(row: @row, data:)
    assert_includes text, "#+QUALITY_PROFILE: core\n"
    assert_equal 1, text.scan(/^\*\*\* ex-/).size
    assert_includes text, ":LEVEL: neutral\n"
  end

  def test_no_example_renderer_writes_a_short_entry_for_a_narrow_term_only
    renderer = BccwjBatch::Renderer.new(sources: [@row], sha256: EntryValidator::KNOWN_JMDICT_SHA256S.first,
                                        created_at: '2026-12-23', examples: 0)
    data = good_data.merge('examples' => [])
    data['senses'] = data['senses'].map { |gloss, _note| [gloss, ''] }
    everyday = Authoring::ItemCheck.run(renderer, { '1' => [@row, data] })
    assert(everyday.fetch('1').any? { |m| m.include?('only narrow terms') }, everyday.inspect)

    row = Marshal.load(Marshal.dump(@row))
    row['entry']['senses'].each { |s| s['fields'] = ['comp'] }
    (row['entry']['written_forms'] + row['entry']['readings']).each { |f| f['priorities'] = [] }
    assert_equal({}, Authoring::ItemCheck.run(renderer, { '1' => [row, data] }))
    text = renderer.render_text(row:, data:)
    assert_includes text, "#+QUALITY_PROFILE: core\n"
    refute_match(/LEARNER_PRIORITY|Learner notes|Examples/, text)
  end

  def test_three_example_renderer_still_writes_a_learner_entry
    assert_includes @renderer.render_text(row: @row, data: good_data), "#+QUALITY_PROFILE: learner\n"
    assert_raises(ArgumentError) { BccwjBatch::Renderer.new(sources: [@row], examples: 2) }
  end
end
