# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'json'
require 'sqlite3'
require 'tmpdir'
require_relative 'dictionary_sources/jmdict'
require_relative 'entry_validator'

# The SQLite copy of the JMdict archive the selectors read
# (tmp/jmdict_cache.sqlite). It holds every entry a file name can be made for:
# written is the first spelling, reading the first one that gives plain romaji
# (シーエム rather than シー・エム).
module JmdictCache
  # Bump when the contents change for any reason but romaji, so an older cache is refused. 2: Latin-letter
  # words, readings with ・ or 、 and JMdict's proper names (ids from 5,000,000).
  FORMAT = '2'
  PLAIN_ROMAJI = /\A[a-z0-9_-]+\z/
  MORAE = ('ぁ'..'ゖ').to_a + ('ァ'..'ヺ').to_a
  MODIFIERS = %w[ぁ ぃ ぅ ぇ ぉ っ ゃ ゅ ょ ァ ィ ゥ ェ ォ ッ ャ ュ ョ ー ・ 、].push('').freeze

  module_function

  # FORMAT and a digest of how each mora is romanised: readings are chosen by
  # their romaji, so a cache built before a romaji change lacks words.
  def format_key
    @format_key ||= begin
      romaji = MORAE.product(MODIFIERS).map { |pair| EntryValidator.to_romaji(pair.join) }
      "#{FORMAT}-#{Digest::SHA256.hexdigest(romaji.join(' '))[0, 12]}"
    end
  end

  # Builds the cache at path (replacing it only when complete) and returns the
  # number of entries. Parsing takes nearly all the time, so it is split over
  # workers processes.
  def build(path:, archive:, workers: 1)
    jmdict = DictionarySources::Jmdict.new(archive)
    FileUtils.mkdir_p(File.dirname(path))
    partial = "#{path}.partial"
    FileUtils.rm_f(partial)
    count = Dir.mktmpdir('jmdict-cache') do |dir|
      # Parsed before the database opens: a SQLite handle must not cross a fork.
      parts = parse(jmdict, dir, workers)
      write(partial, parts, jmdict.archive_sha256)
    end
    File.rename(partial, path)
    count
  end

  def write(path, parts, sha256)
    db = SQLite3::Database.new(path)
    create_tables(db)
    count = 0
    db.transaction do
      insert = %w[entries:5 keb_reb:3 reb:2 keb:2].to_h do |spec|
        table, columns = spec.split(':')
        [table, db.prepare("INSERT INTO #{table} VALUES (#{(['?'] * columns.to_i).join(', ')})")]
      end
      parts.each do |part|
        File.foreach(part, encoding: 'UTF-8') do |line|
          insert_row(insert, JSON.parse(line))
          count += 1
        end
      end
      insert.each_value(&:close)
      db.execute('INSERT INTO meta VALUES (?, ?), (?, ?)', ['sha256', sha256, 'format', format_key])
    end
    db.execute_batch(<<~SQL)
      CREATE INDEX idx_keb_reb ON keb_reb (written, reading);
      CREATE INDEX idx_reb ON reb (reading);
      CREATE INDEX idx_keb ON keb (written);
    SQL
    db.close
    count
  end

  # Writes the row of every entry as a line of JSON into one file per worker and
  # returns the files. Worker n parses entries n, n + workers, ...
  def parse(jmdict, dir, workers)
    parts = Array.new(workers) { |n| File.join(dir, n.to_s) }
    pids = parts.each_with_index.map do |part, n|
      fork do
        File.open(part, 'w:UTF-8') do |out|
          jmdict.each_entry(offset: n, step: workers) do |entry|
            row = row_for(entry)
            out.puts(JSON.generate(row)) if row
          end
        end
        exit!(0)
      end
    end
    failed = pids.count { |pid| !Process.wait2(pid).last.success? }
    raise "#{failed} of #{workers} JMdict parsers failed" if failed.positive?

    parts
  end

  def current?(db) = db.get_first_value("SELECT value FROM meta WHERE key = 'format'") == format_key

  # What the tables need of one entry, or nil when no reading gives plain romaji.
  def row_for(entry)
    written = entry[:written_forms].map { |k| k[:text] }
    readings = entry[:readings].map { |r| r[:text] }
    reading, romaji = readings.lazy.map { |r| [r, EntryValidator.to_romaji(r)] }.find { |_, latin| latin.match?(PLAIN_ROMAJI) }
    return nil unless reading

    [entry[:ent_seq].to_i, written.first || reading, reading, romaji, written, readings, JSON.generate(entry)]
  end

  def create_tables(db)
    db.execute_batch(<<~SQL)
      PRAGMA synchronous = OFF;
      PRAGMA journal_mode = MEMORY;
      CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
      CREATE TABLE entries (id INTEGER PRIMARY KEY, written TEXT, reading TEXT, romaji TEXT, entry_json TEXT);
      CREATE TABLE keb_reb (written TEXT, reading TEXT, id INTEGER);
      CREATE TABLE reb (reading TEXT, id INTEGER);
      CREATE TABLE keb (written TEXT, id INTEGER);
    SQL
  end

  def insert_row(insert, row)
    id, word, reading, romaji, written, readings, json = row
    insert['entries'].execute(id, word, reading, romaji, json)
    readings.each { |r| insert['reb'].execute(r, id) }
    written.each { |w| insert['keb'].execute(w, id) }
    (written.empty? ? readings : written).each { |w| readings.each { |r| insert['keb_reb'].execute(w, r, id) } }
  end
end
