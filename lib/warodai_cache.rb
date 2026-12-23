# frozen_string_literal: true

require 'fileutils'
require 'sqlite3'
require_relative 'dictionary_sources/warodai'

# The SQLite copy of the Warodai cards the selectors look words up in
# (tmp/warodai_cache.sqlite). It holds Warodai text (CC BY-NC-ND): never commit
# or publish it.
module WarodaiCache
  TABLES = <<~SQL
    PRAGMA synchronous = OFF;
    PRAGMA journal_mode = MEMORY;
    CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
    CREATE TABLE cards (card_id TEXT PRIMARY KEY, polivanov TEXT, kana_raw TEXT, written_raw TEXT, body TEXT);
    CREATE TABLE forms (written TEXT, reading TEXT, card_id TEXT);
    CREATE TABLE kana_index (reading TEXT, card_id TEXT);
    CREATE TABLE written_index (written TEXT, card_id TEXT);
  SQL
  INDEXES = <<~SQL
    CREATE INDEX idx_forms ON forms (written, reading);
    CREATE INDEX idx_k_index ON kana_index (reading);
    CREATE INDEX idx_w_index ON written_index (written);
  SQL

  module_function

  # Builds the cache at path from the cards under root, replacing it only when
  # complete.
  def build(path:, root:)
    warodai = DictionarySources::Warodai.new(root)
    FileUtils.mkdir_p(File.dirname(path))
    partial = "#{path}.partial"
    FileUtils.rm_f(partial)
    db = SQLite3::Database.new(partial)
    db.execute_batch(TABLES)
    db.transaction do
      insert = { 'cards' => 5, 'forms' => 3, 'kana_index' => 2, 'written_index' => 2 }.to_h do |table, columns|
        [table, db.prepare("INSERT INTO #{table} VALUES (#{(['?'] * columns).join(', ')})")]
      end
      warodai.each_card { |card| insert_card(insert, card) }
      insert.each_value(&:close)
      db.execute("INSERT INTO meta VALUES ('sha256', ?)", [warodai.cards_sha256])
    end
    db.execute_batch(INDEXES)
    db.close
    File.rename(partial, path)
  end

  def insert_card(insert, card)
    id = card[:card_id]
    insert['cards'].execute(id, card[:polivanov], card[:kana_raw], card[:written_raw], card[:body_lines].join("\n"))
    readings = card[:kana_forms].map { |form| DictionarySources::Warodai.searchable_form(form) }
    written = card[:written_forms].map { |form| DictionarySources::Warodai.searchable_form(form) }
    readings.each { |reading| insert['kana_index'].execute(reading, id) }
    written.each { |form| insert['written_index'].execute(form, id) }
    # A kana-only card is found under each reading, paired with itself.
    pairs = written.empty? ? readings.zip(readings) : written.product(readings)
    pairs.each { |form, reading| insert['forms'].execute(form, reading, id) }
  end

  # Warodai#cards_sha256 of the cards the cache was built from, or nil.
  def source_sha256(path)
    return nil unless File.exist?(path)

    db = SQLite3::Database.new(path, readonly: true)
    db.get_first_value("SELECT value FROM meta WHERE key = 'sha256'")
  rescue SQLite3::SQLException
    nil
  ensure
    db&.close
  end
end
