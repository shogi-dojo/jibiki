# frozen_string_literal: true

module Authoring
  # Builds the compact authoring prompt. The static RULES block never varies
  # between batches (so providers can cache it); only the word lines change.
  # The model writes Ukrainian content only: everything else in an entry is
  # derived mechanically from JMdict.
  module Prompt
    NOTE_MAX_CHARS = 200
    WARODAI_MAX_CHARS = 150

    RULES_TEMPLATE = <<~RULES
      You write content for a Japanese–Ukrainian learner dictionary. Reply with the requested lines only: no prose, no Markdown, no code fences, no tools.

      For each word @N you get its English JMdict senses S1..Sk and an optional Russian Warodai excerpt (W:). Warodai is for disambiguation only: never copy or translate it.

      Reply per word, in this exact format (fields separated by "|", never use "|" inside a field):
      @N p=<number of the most common sense>
      G1|<Ukrainian gloss for S1>|<Ukrainian learner note for S1>
      ... one G line per sense, G1..Gk, none skipped ...
      E|<Japanese sentence>|<Ukrainian translation>|<focus>
      %<more_examples>sWrite each word once: no second, corrected copy of a word.

      Glosses: original, idiomatic Ukrainian equivalents (synonyms separated by "; "), matching that sense only.
      Notes: 1–2 sentences, at most #{NOTE_MAX_CHARS} characters, adding something the gloss does not say (usage, register, typical collocation, nuance vs. near-synonyms). Never repeat the gloss.
      %<examples_rule>s Natural modern Japanese. When the word's spelling has a commoner reading than the one in 【】 (大酒【たいしゅ】 is usually read おおざけ), write a sentence where a reader would use the given one: its register, field, period or a set phrase. The sentence must contain the word: <focus> is the word exactly as it appears in the sentence (an inflected form such as 食べた for 食べる); leave <focus> empty when the word appears unchanged.
      Ukrainian: natural modern Ukrainian, no Russianisms or calques; keep euphony (у/в, з/із/зі, і/й); straight apostrophe '. Avoid Japanese personal and place names; if one is unavoidable, transliterate it with the NJS system (ші, чі, джі, ґ, дз, шьо — never сі, ті, дзі, г).
    RULES

    EXAMPLE_RULES = {
      3 => ["E|...\nE|...\n",
            'Examples: exactly 3, all for sense p, graded: 1) short and simple, 2) everyday sentence, 3) longer, more complex.'],
      1 => ['', 'Examples: exactly 1, for sense p: an everyday sentence.'],
      0 => ['', '']
    }.freeze
    EXAMPLE_COUNTS = EXAMPLE_RULES.keys.freeze

    EXAMPLE_LINE = "E|<Japanese sentence>|<Ukrainian translation>|<focus>\n"
    READINGS_RULE = <<~RULE
      <reading> (required on every E line, also when <focus> is empty: E|ja|uk||reading): the whole sentence in hiragana, no spaces, same punctuation, kana in the sentence kept as they are (katakana written as hiragana).
    RULE
    # A short entry (docs/org-format.md §19.1) has no E lines and needs no notes.
    NOTE_OPTIONAL_RULE = <<~RULE
      These are narrow terms: write no example sentences. Leave the note empty (G1|<gloss>|) unless the gloss alone would mislead or puzzle the reader.
    RULE
    # One fixed system prompt per example count and reading mode, so each stays
    # cacheable. The reading field goes into the format line itself: models
    # skim past a field that only a later rule mentions.
    SYSTEM = EXAMPLE_RULES.to_h do |count, (more, rule)|
      plain = format(RULES_TEMPLATE, more_examples: more, examples_rule: rule)
      if count.zero?
        short = plain.lines.reject { |line| line == EXAMPLE_LINE || line.include?('<focus> is the word') }.join + NOTE_OPTIONAL_RULE
        next [count, { false => short.freeze, true => short }.freeze]
      end

      with = plain.sub(EXAMPLE_LINE, EXAMPLE_LINE.sub("\n", "|<reading>\n")) + READINGS_RULE
      [count, { false => plain.freeze, true => with.freeze }.freeze]
    end.freeze
    RULES = SYSTEM.fetch(3).fetch(false)
    RULES_WITH_READINGS = SYSTEM.fetch(3).fetch(true)

    module_function

    # rows: selection rows (see BccwjBatch::Selector) in batch order.
    # numbers: the item number for each row (defaults to 1..n).
    # errors: { number => [messages] } from a previous attempt, for retries.
    # examples: how many example sentences each word gets (see EXAMPLE_COUNTS).
    def build(rows, numbers: nil, errors: {}, readings: false, examples: 3)
      numbers ||= (1..rows.size).to_a
      user = +''
      unless errors.empty?
        user << "Your previous reply had problems. Rewrite only these words, fixing:\n"
        errors.sort_by { |n, _| n.to_i }.each do |n, messages|
          user << "@#{n}: #{messages.join('; ')}\n"
        end
        user << "\n"
      end
      rows.zip(numbers).each { |row, n| user << word_block(n, row) << "\n" }
      { system: SYSTEM.fetch(examples).fetch(readings), user: }
    end

    def word_block(number, row)
      head = row['written'] == row['reading'] ? row['written'] : "#{row['written']}【#{row['reading']}】"
      lines = ["@#{number} #{head}"]
      english_senses(row).each_with_index do |sense, idx|
        tags = Array(sense['parts_of_speech']) + Array(sense['miscellaneous']) + Array(sense['fields'])
        glosses = sense['glosses'].select { |g| g['lang'] == 'eng' }.map { |g| g['text'] }.join('; ')
        lines << "S#{idx + 1}#{tags.empty? ? '' : " (#{tags.join(', ')})"} #{glosses}"
      end
      warodai = warodai_excerpt(row)
      lines << "W: #{warodai}" if warodai
      lines.join("\n")
    end

    def english_senses(row)
      row.fetch('entry').fetch('senses').select { |s| s['glosses'].any? { |g| g['lang'] == 'eng' } }
    end

    def warodai_excerpt(row)
      card = Array(row['warodai_cards']).first
      return nil unless card

      text = card['body'].to_s.gsub(/<[^>]+>/, '').gsub(/\s+/, ' ').strip
      return nil if text.empty?

      text.length > WARODAI_MAX_CHARS ? "#{text[0, WARODAI_MAX_CHARS]}…" : text
    end
  end
end
