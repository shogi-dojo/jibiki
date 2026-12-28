# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/authoring/sense_review"
require_relative "support/authoring_rows"

class AuthoringSenseReviewTest < Minitest::Test
  Review = Authoring::SenseReview

  def setup
    examples = [["青になった。", "よみ", "Уже зелене."], ["青が好きだ。", "よみ", "Люблю синій."]]
    @items = { "1" => Review.from_cycle(AuthoringRows.ao, { "primary_sense" => 2, "examples" => examples }) }
  end

  def test_prompt_shows_senses_and_sentences_but_not_the_answer
    user = Review.prompt(@items)[:user]

    assert_match(/^S2 /, user)
    assert_includes user, "E1 青になった。\nE2 青が好きだ。"
    refute_match(/p=|Уже|よみ|^W:/, user)
  end

  def test_an_entry_is_reviewed_by_the_sense_each_example_stands_under
    gloss = Struct.new(:text, :lang)
    sense = Struct.new(:english_glosses, :parts_of_speech, :miscellaneous, :fields, :examples)
    example = Struct.new(:ja, :uk)
    entry = Struct.new(:jmdict_id, :primary_reading, :written_forms, :senses).new(
      1_381_380, "あお", [Struct.new(:text).new("青")],
      [sense.new([gloss.new("blue", "eng")], ["n"], [], [], [example.new("青が好きだ。", "Люблю синій.")]),
       sense.new([gloss.new("Blau", "ger")], [], [], [], [example.new("x", "x")]),
       sense.new([gloss.new("green light", "eng")], ["n"], [], [], [example.new("青になった。", "Уже зелене.")])]
    )
    items = { "1" => Review.from_entry(entry) }

    assert_equal "@1 青【あお】\nS1 (n) blue\nS2 (n) green light\nE1 青が好きだ。\nE2 青になった。", Review.prompt(items)[:user]
    assert_equal(["青になった。"], Review.flags(items, { ["1", 0] => [1], ["1", 1] => [1] }).map { |f| f["ja"] })
  end

  def test_parse_reads_one_or_several_senses_and_skips_prose
    text = "Here you are:\n@1 E1=2\n@1 E2=1, 3\n@2 E1=S1\n@2 E2=0\n"

    assert_equal({ ["1", 0] => [2], ["1", 1] => [1, 3], ["2", 0] => [1], ["2", 1] => [0] }, Review.parse(text))
  end

  def test_a_reply_without_answers_is_refused
    assert_equal "@1 E1=2\n", Review.check("@1 E1=2\n")
    error = assert_raises(Review::NoAnswers) { Review.check("Usage Limit Reached\n\nTry later.") }
    assert_includes error.message, "Usage Limit Reached"
  end

  def test_flags_sentences_that_miss_the_main_sense_or_got_no_answer
    assert_empty Review.flags(@items, { ["1", 0] => [2], ["1", 1] => [1, 2] })

    wrong = Review.flags(@items, { ["1", 0] => [2], ["1", 1] => [1] })
    assert_equal [["青が好きだ。", 2, [1]]], wrong.map { |f| f.values_at("ja", "sense", "senses") }

    assert_equal [nil, nil], Review.flags(@items, {}).map { |f| f["senses"] }
  end
end
