# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../lib/reading_alignment'

class ReadingAlignmentTest < Minitest::Test
  MINT = 'ベランダのミントが伸びてきたので、葉を何枚か摘んで、食後に飲むお茶に入れた。'

  def test_accepts_a_reading_of_the_sentence
    assert ReadingAlignment.matches?(MINT, 'べらんだのみんとがのびてきたので、はをなんまいかつんで、しょくごにのむおちゃにいれた。')
  end

  # Sets 416-425: the model left a self-correction in the reading.
  def test_rejects_a_self_correction_left_in_the_reading
    refute ReadingAlignment.matches?(MINT, 'べらんだのみんとがのびてきたので、はをなんまいつか、ではなく、はをなんまいかつんで、しょくごにのむおちゃにいれた。')
  end

  def test_ignores_punctuation_spaces_and_ruby
    assert ReadingAlignment.matches?('怪我がひどかったため、一ヶ月入院することになった。',
                                     'けが が ひどかった ため いっかげつ、 にゅういん する こと に なった')
    assert ReadingAlignment.matches?('事実が明白になる。', 'じじつ[事実]がめいはく[明白]になる。')
  end

  def test_accepts_katakana_kept_in_the_reading
    assert ReadingAlignment.matches?('自分のチャリを停めた。', 'じぶんのチャリをとめた。')
    assert ReadingAlignment.matches?('自分のチャリを停めた。', 'じぶんのちゃりをとめた。')
  end

  def test_reads_counters_digits_and_latin_as_slots
    assert ReadingAlignment.matches?('数ヶ月かかる。', 'すうかげつかかる。')
    assert ReadingAlignment.matches?('約3ヶ月で終わる。', 'やくさんかげつでおわる。')
    assert ReadingAlignment.matches?('憧れのIT企業に応募した。', 'あこがれのアイティーきぎょうにおうぼした。')
  end

  def test_allows_long_kanji_readings
    assert ReadingAlignment.matches?('志を持つ。', 'こころざしをもつ。')
    assert ReadingAlignment.matches?('承りました。', 'うけたまわりました。')
  end

  def test_rejects_a_dropped_particle
    refute ReadingAlignment.matches?('大空へと飛び去る。', 'おおぞらへとびさる。')
  end

  def test_rejects_wrong_okurigana
    refute ReadingAlignment.matches?('仲間と培ってきた絆。', 'なかまとつちかわれてきたきずな。')
  end

  def test_rejects_a_big_tsu_for_a_small_one
    refute ReadingAlignment.matches?('課題であった。', 'かだいであつた。')
  end

  def test_rejects_zero_width_spaces
    refute ReadingAlignment.matches?('できるようになった。', "できるようになっ​​た。")
  end

  def test_rejects_a_reading_far_too_long_for_its_kanji
    refute ReadingAlignment.matches?('葉を摘む。', 'はをかなりたくさんのはっぱつむ。')
  end

  # Sets 446-465 and an older entry: English words the slack let through.
  def test_rejects_latin_letters_the_sentence_does_not_have
    refute ReadingAlignment.matches?('学会で発表した研究。', 'がっかいでhappyはっぴょうしたけんきゅう。')
    refute ReadingAlignment.matches?('頭の真上に位置し、', 'あたまのまうえにいlobsterちし、')
    assert ReadingAlignment.matches?('IT企業に応募した。', 'ITきぎょうにおうぼした。')
  end

  def test_skips_empty_text
    assert ReadingAlignment.matches?('', 'よみ')
    assert ReadingAlignment.matches?('文', '')
  end
end
