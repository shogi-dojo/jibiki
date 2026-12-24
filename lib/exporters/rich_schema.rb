# frozen_string_literal: true

module Exporters
  module RichSchema
    def self.create_tables(db, search_index: true)
      db.create_table(:metadata) do |t|
        t.string :key, primary_key: true
        t.string :value, null: false
      end

      db.create_table(:entries) do |t|
        t.integer :jmdict_id, primary_key: true
        t.string :title, null: false
        t.string :primary_reading
        t.string :romaji
        t.string :entry_status
        t.string :quality_profile
        t.string :created_at
        t.string :updated_at
      end

      db.create_table(:written_forms) do |t|
        t.string :id, primary_key: true
        t.integer :jmdict_id, null: false
        t.integer :position, null: false
        t.string :text, null: false
        t.string :information
        t.string :priorities
      end

      db.create_table(:readings) do |t|
        t.string :id, primary_key: true
        t.integer :jmdict_id, null: false
        t.integer :position, null: false
        t.string :text, null: false
        t.integer :no_kanji, null: false # SQLite uses INTEGER for booleans
        t.string :applies_to_written_forms
        t.string :information
        t.string :priorities
      end

      db.create_table(:senses) do |t|
        t.string :id, primary_key: true
        t.integer :jmdict_id, null: false
        t.integer :position, null: false
        t.integer :source_sense_index, null: false
        t.string :learner_priority
        t.string :superseded_by
        t.string :applies_to_written
        t.string :applies_to_readings
        t.string :parts_of_speech
        t.string :misc
        t.string :fields
        t.string :dialects
        t.string :sense_information
      end

      db.create_table(:english_glosses) do |t|
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :text, null: false
        t.string :gloss_type
        t.string :lang
        t.string :gender
        t.primary_key [:sense_id, :position]
      end

      db.create_table(:ukrainian_glosses) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :text, null: false
        t.string :qualifier
        t.string :status
        t.string :translator_id
        t.string :translated_at
        t.string :reviewer_id
        t.string :reviewed_at
        t.string :source_type
        t.string :license
      end

      db.create_table(:russian_references) do |t|
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.integer :source_sense_index, null: false
        t.string :text, null: false
        t.primary_key [:sense_id, :position]
      end

      db.create_table(:learner_notes) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :uk, null: false
        t.string :level
        t.string :register
        t.string :status
        t.string :author_id
        t.string :created_at
        t.string :license
        t.string :source_type
      end

      db.create_table(:examples) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :ja, null: false
        t.string :reading, null: false
        t.string :romaji
        t.string :uk, null: false
        t.string :en
        t.string :focus
        t.string :level
        t.string :register
        t.string :status
        t.string :author_id
        t.string :created_at
        t.string :license
        t.string :source_type
        t.string :source_id
        t.string :source_url
      end

      db.create_table(:collocations) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :ja, null: false
        t.string :reading, null: false
        t.string :uk, null: false
        t.string :pattern
        t.string :register
        t.string :status
        t.string :author_id
        t.string :created_at
        t.string :license
        t.string :source_type
      end

      db.create_table(:constructions) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :relation, null: false
        t.string :target, null: false
        t.string :target_id
        t.string :status
        t.string :author_id
        t.string :created_at
        t.string :license
        t.string :source_type
      end

      db.create_table(:related_words) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :relation, null: false
        t.string :target, null: false
        t.string :target_id
        t.string :status
        t.string :author_id
        t.string :created_at
        t.string :license
        t.string :source_type
      end

      db.create_table(:idioms) do |t|
        t.string :id, primary_key: true
        t.string :sense_id, null: false
        t.integer :position, null: false
        t.string :ja, null: false
        t.string :reading, null: false
        t.string :uk, null: false
        t.string :en
        t.string :level
        t.string :register
        t.string :status
        t.string :author_id
        t.string :created_at
        t.string :license
        t.string :source_type
      end

      db.create_table(:pitch_accents) do |t|
        t.string :id, primary_key: true
        t.integer :jmdict_id, null: false
        t.string :reading_id
        t.string :system
        t.integer :mora_count
        t.integer :drop_after
        t.string :pattern
        t.string :mora_pattern
        t.string :context
        t.string :source_id
        t.string :source_version
        t.string :source_url
        t.string :license
        t.string :status
        t.string :verified_at
      end

      db.create_table(:vocab_mapping) do |t|
        t.integer :jmdict_id, null: false
        t.integer :vocab_id, null: false
        t.string :writing
        t.string :reading
        t.integer :is_main # SQLite INTEGER boolean
        t.primary_key [:jmdict_id, :vocab_id]
      end

      if search_index
        db.run "CREATE VIRTUAL TABLE entry_search USING fts4(jmdict_id, writings, readings, romaji, uk_glosses, en_glosses, notindexed=jmdict_id, tokenize=unicode61);"
      end

      create_indexes(db)
    end

    # Consumers look rows up by entry or by sense; without these every such
    # query is a table scan.
    def self.create_indexes(db)
      %i[written_forms readings senses pitch_accents].each do |table|
        db.add_index table, :jmdict_id
      end

      %i[ukrainian_glosses learner_notes examples collocations
         constructions related_words idioms].each do |table|
        db.add_index table, :sense_id
      end

      db.add_index :vocab_mapping, :vocab_id
    end
  end
end
