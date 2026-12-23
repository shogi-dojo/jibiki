# frozen_string_literal: true

require 'json'
require 'set'
require_relative 'bccwj_batch'
require_relative 'entry_validator'

module BccwjBatch
  # The second selection source, for when the BCCWJ pool runs dry: every JMdict
  # entry in a fixed learner-priority order, emitted as the same candidate rows
  # as BccwjBatch::Selector so author_cycle.rb, the renderer, jb checkpoint and
  # the ledgers need no change.
  #
  # Order (tiers, then a key within each tier):
  #   1 priority   news1/ichi1/spec1/spec2/gai1 on any form, by nfXX band
  #   2 priority2  only news2/ichi2/gai2, by nfXX band
  #   3 warodai    no priority tag, at least one Warodai card
  #   4 other      no priority tag, no Warodai card
  #   5 marginal   no priority tag, every English sense specialised (a field
  #                tag) or rare
  # Ties break on JMdict id: the low ids are the original EDICT core, which is
  # on the whole commoner than later additions.
  #
  # Skipped outright: names (n-pr or a name misc tag on every English sense),
  # archaic-only entries (every English sense arch or obs), numerals and marks
  # (first English sense num or unc, or digits in the lemma), entries without
  # an English sense and lemmas BccwjBatch.clean_lemma? rejects.
  #
  # Ranks are computed over the whole cache, added entries included, so a
  # word's rank does not move as the dictionary grows; the ledgers' highest
  # JMdict rank is where the next cycle resumes. A new JMdict release can shift
  # ranks: rerun once from --min-rank 1 then (added entries are skipped).
  #
  # With jmdict (the archive) given, it selects something else: every entry with
  # a priority tag that entries/ still lacks, commonest first, whatever kind of
  # word it is. That is what this order and the BCCWJ selector skip (十二,
  # Ｔシャツ, 十四日, ベートーヴェン), so a cycle can close those gaps before rarer
  # words. It reads the archive because the cache leaves out Latin-letter words.
  # Its rows have their own source name and ranks (1..n within the selection).
  class JmdictSelector
    SOURCE_NAME = 'JMdict Priority'
    COMMON_SOURCE_NAME = 'JMdict Common'
    HIGH_PRIORITY = %w[news1 ichi1 spec1 spec2 gai1].freeze
    LOW_PRIORITY = %w[news2 ichi2 gai2].freeze
    # JMnedict-style name types as JMdict tags them (not fem/male: in JMdict
    # proper those mark female and male language, not names).
    NAME_MISC = %w[person place surname given company organization work product station group
                   char creat dei doc ev fict leg myth obj oth relig serv ship unclass].freeze
    NAME_POS = %w[n-pr].freeze
    ARCHAIC_MISC = %w[arch obs].freeze
    # Numerals and marks ("forty", "kanji repetition mark") are compositional
    # or not words at all; BccwjBatch::Selector skips 数詞 the same way.
    SKIP_HEAD_POS = %w[num unc].freeze
    DIGITS = /[0-9０-９]/
    RARE_MISC = %w[rare].freeze
    TIERS = { 1 => 'priority', 2 => 'priority2', 3 => 'warodai', 4 => 'other', 5 => 'marginal' }.freeze
    NO_BAND = 99

    Ranked = Struct.new(:rank, :id, :tier, :written, :reading, keyword_init: true)

    # The tier for one JMdict entry (1..5), or nil when it is skipped.
    def self.tier(entry, has_warodai:)
      senses = english_senses(entry)
      return nil if senses.empty?
      return nil if Array(senses.first['parts_of_speech']).intersect?(SKIP_HEAD_POS)
      return nil if senses.all? { |s| name_sense?(s) }
      return nil if senses.all? { |s| (misc(s) & ARCHAIC_MISC).any? }

      common = common_tier(entry)
      return common if common
      return 5 if senses.all? { |s| Array(s['fields']).any? || (misc(s) & RARE_MISC).any? }

      has_warodai ? 3 : 4
    end

    # 1 or 2 for an entry with a priority tag, else nil.
    def self.common_tier(entry)
      tags = priority_tags(entry)
      return 1 if tags.intersect?(HIGH_PRIORITY)

      2 if tags.intersect?(LOW_PRIORITY)
    end

    # Sort key within the whole order: tier, then nfXX band (lower is
    # commoner; 99 when absent), then more high-priority tags first, then id.
    def self.sort_key(tier, entry, id)
      tags = priority_tags(entry)
      band = tags.filter_map { |t| t[/\Anf(\d+)\z/, 1]&.to_i }.min || NO_BAND
      band = NO_BAND if tier > 2
      [tier, band, -(tags & HIGH_PRIORITY).size, id.to_i]
    end

    def self.english_senses(entry)
      Array(entry['senses']).select { |s| Array(s['glosses']).any? { |g| g['lang'] == 'eng' } }
    end

    def self.misc(sense) = Array(sense['miscellaneous'])

    def self.name_sense?(sense)
      Array(sense['parts_of_speech']).intersect?(NAME_POS) || misc(sense).intersect?(NAME_MISC)
    end

    def self.priority_tags(entry)
      forms = Array(entry['written_forms'] || entry['kanji']) + Array(entry['readings'])
      forms.flat_map { |f| Array(f['priorities']) }.uniq
    end

    def initialize(jmdict_db:, warodai_db:, entries_dir: 'entries', min_rank: 1, limit: 500, excluded_words: [],
                   jmdict: nil)
      @jmdict_db = jmdict_db
      @warodai_db = warodai_db
      @entries_dir = entries_dir
      @min_rank = min_rank.to_i
      @limit = limit.to_i
      @excluded_words = excluded_words.to_set
      @jmdict = jmdict
    end

    # Every eligible entry in order, as Ranked rows (rank 1 first).
    def ranked = @ranked ||= @jmdict ? rank_common : rank_all

    def select(source_url:, source_sha256:)
      seen_words = Set.new
      candidates = []
      ranked.each do |row|
        break if candidates.size >= @limit
        next if row.rank < @min_rank || existing_ids.include?(row.id)
        next if @excluded_words.include?(row.written)
        next unless seen_words.add?([row.written, row.reading])

        candidate = build_candidate(row, source_url:, source_sha256:)
        candidates << candidate if candidate
      end
      candidates
    end

    private

    def rank_all
      keyed = []
      @jmdict_db.execute('SELECT id, written, reading, entry_json FROM entries') do |id, written, reading, json|
        next unless BccwjBatch.clean_lemma?(written, reading) && !written.match?(DIGITS)

        entry = JSON.parse(json)
        tier = self.class.tier(entry, has_warodai: warodai?(written, reading, entry))
        keyed << [self.class.sort_key(tier, entry, id), id, tier, written, reading] if tier
      end
      number(keyed)
    end

    # Added entries are left out before ranking: the ranks only order this
    # selection, nothing resumes from them.
    def rank_common
      @common = {}
      keyed = @jmdict.common_entries(except: existing_ids).filter_map do |parsed|
        entry = JSON.parse(JSON.generate(parsed))
        next if self.class.english_senses(entry).empty?

        # シー・エム and シーエム are one reading; file names need the plain one.
        readings = entry['readings'].map { |r| r['text'] }
        reading = readings.find { |r| EntryValidator.to_romaji(r).match?(/\A[a-z0-9_-]+\z/) } or next
        id = entry['ent_seq'].to_i
        @common[id] = entry
        tier = self.class.common_tier(entry)
        [self.class.sort_key(tier, entry, id), id, tier, entry['written_forms'].first&.fetch('text') || reading, reading]
      end
      number(keyed)
    end

    def number(keyed)
      keyed.sort_by(&:first).each_with_index.map do |(_, id, tier, written, reading), idx|
        Ranked.new(rank: idx + 1, id:, tier:, written:, reading:)
      end
    end

    def existing_ids
      @existing_ids ||= Dir.glob(File.join(@entries_dir, '*', '*.org')).to_set { |p| File.basename(p).to_i }
    end

    def build_candidate(row, source_url:, source_sha256:)
      romaji = EntryValidator.to_romaji(row.reading)
      path = File.join(@entries_dir, (row.id / 1000).to_s, "#{row.id}-#{romaji}.org")
      return nil if File.exist?(path)

      entry = @common&.fetch(row.id) ||
              JSON.parse(@jmdict_db.get_first_value('SELECT entry_json FROM entries WHERE id = ?', [row.id]))
      {
        'level' => source_name,
        'source_name' => source_name,
        'source_order' => row.rank,
        'written' => row.written,
        'raw_written' => row.written,
        'reading' => row.reading,
        'romaji' => romaji,
        'jmdict_id' => row.id.to_s,
        'path' => path,
        'source_guid' => "jmdict-#{row.id}",
        'source_tags' => "JMdict #{TIERS.fetch(row.tier)}",
        'source_url' => source_url,
        'source_page_sha256' => source_sha256,
        'entry' => entry,
        'warodai_cards' => BccwjBatch.warodai_cards(@warodai_db, row.written, row.reading, entry)
      }
    end

    def source_name = @jmdict ? COMMON_SOURCE_NAME : SOURCE_NAME

    def warodai?(written, reading, entry)
      forms = ([written] + Array(entry['written_forms']).map { |k| k['text'] }).compact.uniq
      return true if forms.any? do |form|
        @warodai_db.get_first_value('SELECT 1 FROM forms WHERE written = ? AND reading = ? LIMIT 1', [form, reading])
      end
      return false if written.match?(/\p{Han}/)

      !@warodai_db.get_first_value(
        'SELECT 1 FROM kana_index ki JOIN cards c ON ki.card_id = c.card_id ' \
        "WHERE ki.reading = ? AND (c.written_raw IS NULL OR c.written_raw = '') LIMIT 1", [reading]
      ).nil?
    end
  end
end
