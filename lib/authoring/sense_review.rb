# frozen_string_literal: true

require_relative 'prompt'

module Authoring
  # A blind second reading of a cycle's examples: the model gets each word's
  # English senses and its Japanese sentences, not which sense they were
  # written for, and says which sense every sentence shows. A sentence whose
  # answer leaves out the word's main sense is worth a human look; it is a flag,
  # not a failure, since the reviewer can be wrong too.
  module SenseReview
    SYSTEM = <<~RULES
      You check example sentences for a Japanese dictionary. Reply with the requested lines only: no prose, no Markdown, no tools.

      For each word @N you get its English senses S1..Sk and example sentences E1..Em. For every sentence decide which of the listed senses the word has in it, judging only by the sentence.
      Reply with one line per sentence:
      @N E1=<sense number>
      If the sentence fits several senses equally well, list them: @N E1=1,3
      If the word is not used in any listed sense, or is another word with the same spelling, write 0: @N E1=0
    RULES
    ANSWER = /\A@(\d+)\s+E(\d+)\s*=\s*S?(\d+(?:\s*,\s*S?\d+)*)\s*\z/

    module_function

    # items: { number => [selection row, payload item] }.
    def prompt(items)
      user = items.map do |number, (row, data)|
        block = Prompt.word_block(number, row.except('warodai_cards'))
        sentences = data['examples'].each_with_index.map { |(ja, *), i| "E#{i + 1} #{ja}" }
        [block, *sentences].join("\n")
      end.join("\n")
      { system: SYSTEM, user: }
    end

    # The reply as { [number, example index from 0] => [sense numbers] }.
    def parse(text)
      text.each_line.filter_map { |line| ANSWER.match(line.strip) }.to_h do |m|
        [[m[1], m[2].to_i - 1], m[3].scan(/\d+/).map(&:to_i)]
      end
    end

    # One flag per sentence that does not show the main sense, or that the
    # reply left out ('senses' => nil).
    def flags(items, answers)
      items.flat_map do |number, (row, data)|
        data['examples'].each_with_index.filter_map do |(ja, _reading, uk, *), i|
          senses = answers[[number, i]]
          next if senses&.include?(data['primary_sense'])

          { 'number' => number, 'written' => row['written'], 'jmdict_id' => row['jmdict_id'],
            'primary' => data['primary_sense'], 'senses' => senses, 'ja' => ja, 'uk' => uk }
        end
      end
    end
  end
end
