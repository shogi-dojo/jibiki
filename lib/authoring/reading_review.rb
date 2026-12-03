# frozen_string_literal: true

module Authoring
  # Narrows tmp/<tag>/reading-flags.jsonl (examples where MeCab's reading
  # disagrees with the model's) to the rows worth a person's look. Most flags
  # are MeCab's own mistakes or two valid readings (間 あいだ/ま, 一人
  # ひとり/いちにん); those are dropped here, and the rest come back as the
  # differing span of each reading.
  module ReadingReview
    # Pairs of valid readings that may sit inside a longer differing span.
    CONTAINED = [%w[あいだ ま], %w[ひとり いちにん], %w[あと のち], %w[あと ご], %w[はし はじ], %w[にほ にっぽ],
                 %w[いちば しじょう], %w[たみ みん], %w[ひと じん], %w[ひと にん], %w[なか ちゅう], %w[うえ じょう],
                 %w[した か], %w[とき じ], %w[ところ しょ], %w[もの しゃ], %w[こと じ], %w[いま こん], %w[ほか た],
                 %w[わたし わたくし], %w[いりぐ いりく], %w[おおや だいや]].freeze
    # Pairs that are noise only when they are the whole differing span.
    EXACT = [%w[ふたり ににん], %w[やまみち さんどう], %w[ねんげつ としつき], %w[つち ど], %w[みっか さんにち],
             %w[じつ にち], %w[まち ちょう], %w[せきぶつ いしぼとけ], %w[か えが], %w[いろ しょく], %w[おおぜ たいせ],
             %w[さく しがらみ], %w[あいだ かん], %w[ぜん まえ], %w[みせ てん], %w[ご こ], %w[し じ], %w[じ ち], %w[ん に],
             %w[ば は], %w[り うら], %w[こめ べい], %w[もみじ こうよう], %w[どき じ], %w[ぎょう くだり],
             %w[はたち にじゅうさい], %w[ゆ い], %w[ろ る], %w[えき やく], %w[きょう けい], %w[すべ じゅつ],
             %w[みどりいろ りょくしょく], %w[みやこ と], %w[ひつぎ かん], %w[みなも すいめん], %w[ばん いた],
             %w[もん とい], %w[こうや あらの], %w[せきへき いしかべ], %w[へいふく ひれふ], %w[ふくつう はらいた],
             %w[くだ かん], %w[ほ っぽ], %w[たた とな], %w[ふる こ], %w[だい しろ], %w[けい きょう], %w[ちゅう なか],
             %w[うす すすき], %w[せい しょう], %w[やぶ わ], %w[あら ろ], %w[どうろう とうかご], %w[こぼく ふるき],
             %w[へい ひら], %w[て しゅ], %w[ざかな ぎょ], %w[との しんがり], %w[かつぜつ なめらした],
             %w[あたい ね]].freeze
    # Voiced and half-voiced kana to their plain form (rendaku: ば, ぱ → は).
    PLAIN = 'がぎぐげござじずぜぞだぢづでどばびぶべぼぱぴぷぺぽ'.chars
                .zip('かきくけこさしすせそたちつてとはひふへほはひふへほ'.chars).to_h.freeze

    module_function

    # The flags worth reviewing, as [flag, model_span, analyzer_span].
    def review(flags)
      flags.filter_map do |flag|
        model, analyzer = span(flag['model'].to_s, flag['analyzer'].to_s)
        [flag, model, analyzer] unless noise?(model, analyzer)
      end
    end

    # The differing middle of two readings, after their common prefix and
    # suffix.
    def span(model, analyzer)
      head = 0
      head += 1 while head < model.size && head < analyzer.size && model[head] == analyzer[head]
      tail = 0
      tail += 1 while tail < model.size - head && tail < analyzer.size - head && model[-1 - tail] == analyzer[-1 - tail]
      [model[head...(model.size - tail)], analyzer[head...(analyzer.size - tail)]]
    end

    def noise?(model, analyzer)
      pair = [model, analyzer].sort
      return true if CONTAINED.any? { |x, y| pair == [x, y].sort || swaps?(model, analyzer, x, y) }
      return true if EXACT.any? { |x, y| pair == [x, y].sort }
      return true if model.delete('ー') == analyzer.delete('ー') || model.delete('ーあいうえお') == analyzer.delete('ーあいうえお')
      return true if model.size <= 1 && analyzer.size <= 1

      # A long span that differs only near its start is one misread word
      # that MeCab carried into its neighbours.
      model.size > 6 && analyzer.size > 6 && plain(model.sub(/\A.{0,4}/, '')) == plain(analyzer.sub(/\A.{0,4}/, ''))
    end

    def swaps?(model, analyzer, x, y)
      model.include?(x) && analyzer.include?(y) && model.sub(x, '') == analyzer.sub(y, '')
    end

    def plain(text) = text.chars.map { |c| PLAIN[c] || c }.join
  end
end
