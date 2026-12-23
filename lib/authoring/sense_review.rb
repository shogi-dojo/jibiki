# frozen_string_literal: true

require_relative 'prompt'

module Authoring
  # A blind second reading of example sentences: the model gets each word's
  # English senses and its Japanese sentences, not which sense they were
  # written for, and says which sense every sentence shows. A sentence whose
  # answer leaves out the sense it stands under is worth a human look; it is a
  # flag, not a failure, since the reviewer can be wrong too.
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

    # A reply without a single answer, such as a usage-limit notice.
    class NoAnswers < StandardError; end

    module_function

    # A word to review: a selection row (what Prompt.word_block reads) and its
    # examples, each { ja:, uk:, sense: } with sense the English sense number.
    Item = Struct.new(:row, :examples)

    # A cycle's word: its selection row and the parsed reply (batch-NN.json).
    def from_cycle(row, data)
      Item.new(row.except('warodai_cards'),
               data['examples'].map { |ja, _reading, uk, *| { ja:, uk:, sense: data['primary_sense'] } })
    end

    # A word in entries/. Senses are numbered among the English ones only.
    def from_entry(entry)
      senses = entry.senses.select { |s| english(s).any? }
      row = { 'written' => entry.written_forms.first&.text || entry.primary_reading, 'reading' => entry.primary_reading,
              'jmdict_id' => entry.jmdict_id.to_s, 'entry' => { 'senses' => senses.map { |s| sense_row(s) } } }
      examples = senses.each_with_index.flat_map { |s, i| s.examples.map { |e| { ja: e.ja, uk: e.uk, sense: i + 1 } } }
      Item.new(row, examples)
    end

    def english(sense) = sense.english_glosses.select { |g| g.lang == 'eng' }

    def sense_row(sense)
      { 'parts_of_speech' => sense.parts_of_speech, 'miscellaneous' => sense.miscellaneous, 'fields' => sense.fields,
        'glosses' => english(sense).map { |g| { 'lang' => 'eng', 'text' => g.text } } }
    end

    # items: { number => Item }.
    def prompt(items)
      user = items.map do |number, item|
        sentences = item.examples.each_with_index.map { |e, i| "E#{i + 1} #{e[:ja]}" }
        [Prompt.word_block(number, item.row), *sentences].join("\n")
      end.join("\n")
      { system: SYSTEM, user: }
    end

    # The reply as { [number, example index from 0] => [sense numbers] }.
    def parse(text)
      text.each_line.filter_map { |line| ANSWER.match(line.strip) }.to_h do |m|
        [[m[1], m[2].to_i - 1], m[3].scan(/\d+/).map(&:to_i)]
      end
    end

    # The text itself if it answers anything, so that only answers are saved.
    def check(text)
      raise NoAnswers, "the model gave no answers: #{text.strip[0, 200]}" if parse(text).empty?

      text
    end

    # One flag per sentence that does not show its sense, or that the reply left
    # out ('senses' => nil).
    def flags(items, answers)
      items.flat_map do |number, item|
        item.examples.each_with_index.filter_map do |e, i|
          senses = answers[[number, i]]
          next if senses&.include?(e[:sense])

          { 'number' => number, 'written' => item.row['written'], 'jmdict_id' => item.row['jmdict_id'],
            'sense' => e[:sense], 'senses' => senses, 'ja' => e[:ja], 'uk' => e[:uk] }
        end
      end
    end
  end
end
