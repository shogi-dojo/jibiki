# frozen_string_literal: true

module Authoring
  # Set names as PROGRESS.md spells them ("One Hundred Eighty-fourth") and
  # the next free ledger paths (docs/n10k-next100-<date><letters>.tsv). A cycle
  # over a rank range takes both from the range, so cycles running side by side
  # need no shared numbering.
  module SetNames
    ONES = %w[Zero One Two Three Four Five Six Seven Eight Nine Ten Eleven Twelve Thirteen Fourteen Fifteen
              Sixteen Seventeen Eighteen Nineteen].freeze
    TENS = %w[_ _ Twenty Thirty Forty Fifty Sixty Seventy Eighty Ninety].freeze
    ORDINAL = { 'One' => 'First', 'Two' => 'Second', 'Three' => 'Third', 'Five' => 'Fifth', 'Eight' => 'Eighth',
                'Nine' => 'Ninth', 'Twelve' => 'Twelfth', 'Hundred' => 'Hundredth' }.freeze
    LEDGER_GLOB = 'docs/n10k-next100-*.tsv'

    module_function

    def cardinal(n)
      raise ArgumentError, "#{n} is out of range" unless (1..999).cover?(n)

      hundreds, rest = n.divmod(100)
      words = hundreds.zero? ? [] : ["#{ONES[hundreds]} Hundred"]
      if rest.positive?
        words << (rest < 20 ? ONES[rest] : [TENS[rest / 10], (ONES[rest % 10].downcase unless (rest % 10).zero?)].compact.join('-'))
      end
      words.join(' ')
    end

    def ordinal(n)
      words = cardinal(n)
      last = words[/[A-Za-z]+\z/]
      special = ORDINAL[last.capitalize]
      special = special.downcase if special && last == last.downcase
      replacement = special || (last.end_with?('y') ? "#{last.delete_suffix('y')}ieth" : "#{last}th")
      words.sub(/[A-Za-z]+\z/, replacement)
    end

    def next_set_number(root = '.') = Dir.glob(File.join(root, LEDGER_GLOB)).size + 1

    # The highest BCCWJ rank any ledger records: where the next cycle's
    # selection starts (the selector skips words that already have entries).
    def last_bccwj_rank(root = '.') = last_rank('BCCWJ', root)

    # The highest source_order among ledger rows whose source names source.
    def last_rank(source_name, root = '.')
      Dir.glob(File.join(root, LEDGER_GLOB)).filter_map do |path|
        lines = File.readlines(path, chomp: true, encoding: 'UTF-8')
        header = lines.shift.to_s.split("\t")
        source, order = header.index('source'), header.index('source_order')
        next unless source && order

        lines.map { |l| l.split("\t") }.select { |f| f[source].to_s.include?(source_name) }.map { |f| f[order].to_i }.max
      end.max
    end

    # "41001-41730" as [41001, 41730].
    def parse_ranks(text)
      first, last = text.match(/\A(\d+)-(\d+)\z/)&.captures&.map(&:to_i)
      raise ArgumentError, "bad rank range #{text.inspect}, expected FROM-TO" unless first&.positive? && last >= first

      [first, last]
    end

    def range_set_names(ranks, count) = (1..count).map { |n| "JMdict ranks #{ranks} part #{n}" }

    def range_ledger_paths(ranks, count)
      (1..count).map { |n| format('docs/n10k-next100-jmdict-%<ranks>s-%<n>02d.tsv', ranks:, n:) }
    end

    # count ledger paths for date, using suffixes not yet taken that day:
    # a..z, then aa, ab, ... once a busy day has used all 26 letters.
    def ledger_paths(date, count, root = '.')
      taken = Dir.glob(File.join(root, "docs/n10k-next100-#{date}*.tsv")).map { |p| p[/#{date}([a-z]+)\.tsv\z/, 1] }
      ('a'..'zz').reject { |l| taken.include?(l) }.first(count).map { |l| "docs/n10k-next100-#{date}#{l}.tsv" }
    end
  end
end
