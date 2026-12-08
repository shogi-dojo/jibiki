# frozen_string_literal: true

require_relative 'kana'

# Checks that an example's READING spells out its JA sentence and nothing more.
#
# Kana in the sentence must appear in the reading in the same order, and each
# run of kanji (or digits, Latin letters, 々, ヶ) may take a bounded number of
# reading characters. Punctuation, spaces and ruby brackets are ignored on both
# sides, so a comma the model added or dropped is not an error. What it does
# catch is text that is not a reading: a self-correction left in the reply
# (なんまいつか、ではなく、はをなんまいか), a dropped or extra particle, wrong
# okurigana, or invisible characters such as U+200B.
#
# No regexp is built at run time: the native `jb` is compiled by Spinel
# (tools/jb/DEVELOPING.md), so the alignment is a small reachability table.
module ReadingAlignment
  module_function

  IGNORED = /[\p{P}\p{S}\s]/
  RUBY = /\[[^\]]*\]/
  LATIN = /[A-Za-zＡ-Ｚａ-ｚ]/
  LONG_MARK = 'ー'
  # Kana that must appear verbatim: ぁ (U+3041) .. ゔ (U+3094). ゕ and ゖ come
  # from the counters ヵ and ヶ (三ヶ月 さんかげつ), so they are read like kanji.
  KANA_FIRST = 0x3041
  KANA_LAST = 0x3094
  # Most kanji read in one to three kana; a few take five (志 こころざし).
  KANA_PER_CHAR = 4
  SLACK = 2

  KIND_KANA = 0
  KIND_LONG = 1
  KIND_SLOT = 2

  def matches?(sentence, reading)
    target = normalize(reading.to_s.gsub(RUBY, '')).chars
    kinds, values = tokens(normalize(sentence.to_s))
    return true if kinds.empty? || target.empty?
    # A kanji slot has room for a stray English word (はっぴょう with
    # "happy" in front still fits 発表), so Latin letters in a reading need
    # Latin letters in the sentence.
    return false if LATIN.match?(reading.to_s) && !LATIN.match?(sentence.to_s)

    reach = Array.new(target.length + 1, false)
    reach[0] = true
    kinds.each_with_index do |kind, index|
      reach = step(reach, target, kind, values[index])
      return false unless reach.include?(true)
    end
    reach[target.length]
  end

  def step(reach, target, kind, value)
    out = Array.new(target.length + 1, false)
    reach.each_with_index do |ok, j|
      next unless ok

      if kind == KIND_SLOT
        k = 1
        while k <= value && j + k <= target.length
          out[j + k] = true
          k += 1
        end
      elsif j < target.length
        ch = target[j]
        out[j + 1] = true if kind == KIND_KANA ? ch == value : (ch == LONG_MARK || kana?(ch))
      end
    end
    out
  end

  # Splits a sentence into kana, long marks and slots of everything else.
  def tokens(text)
    kinds = []
    values = []
    text.each_char do |ch|
      if kana?(ch)
        kinds << KIND_KANA
        values << ch
      elsif ch == LONG_MARK
        kinds << KIND_LONG
        values << ch
      elsif kinds.last == KIND_SLOT
        values[-1] += KANA_PER_CHAR
      else
        kinds << KIND_SLOT
        values << KANA_PER_CHAR + SLACK
      end
    end
    [kinds, values]
  end

  def normalize(text)
    Kana.to_hiragana(text.gsub(IGNORED, ''))
  end

  def kana?(ch)
    cp = ch.ord
    cp >= KANA_FIRST && cp <= KANA_LAST
  end
end
