# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/authoring/reading_review'

class AuthoringReadingReviewTest < Minitest::Test
  Review = Authoring::ReadingReview

  def flag(model, analyzer) = { 'batch' => 1, 'number' => '2', 'model' => model, 'analyzer' => analyzer }

  def test_span_is_the_middle_after_common_prefix_and_suffix
    assert_equal %w[とし ねん], Review.span('よくとしには', 'よくねんには')
    assert_equal ['', 'はい'], Review.span('れいや', 'れいはいや')
  end

  def test_real_model_misreadings_are_kept
    [%w[よくとしには よくねんには], %w[ちいさなつぎょうこく ちいさなのうぎょうこく],
     %w[こんかいはこちらいいん こんかいはいいん]].each do |model, analyzer|
      refute Review.noise?(*Review.span(model, analyzer)), "#{model} vs #{analyzer}"
    end
  end

  def test_valid_reading_pairs_are_noise
    assert Review.noise?('ふたり', 'ににん')
    assert Review.noise?('ひとりで', 'いちにんで'), 'a contained pair'
    assert Review.noise?('あいだ', 'ま')
  end

  def test_single_kana_and_long_vowel_differences_are_noise
    assert Review.noise?('ぱ', 'ば')
    assert Review.noise?('', 'み')
    assert Review.noise?('のーと', 'のと')
  end

  def test_a_long_span_differing_only_at_its_start_is_noise
    assert Review.noise?('っぱいぶんのちゃば', 'ちはいぶんのちゃは'), 'rendaku in the tail'
    refute Review.noise?('っぱいぶんのちゃか', 'ちはいぶんのちゃは')
  end

  def test_review_keeps_only_flags_worth_a_look
    flags = [flag('よくとしには', 'よくねんには'), flag('ふたりで', 'ににんで')]

    assert_equal [[flags.first, 'とし', 'ねん']], Review.review(flags)
  end
end
