# frozen_string_literal: true

require 'rbconfig'
require 'rake'
require 'rake/testtask'

# Ruby derives its default external encoding from the locale; when LANG is
# unset or not UTF-8 (GUI-launched shells, CI), that default is US-ASCII and
# reading the UTF-8 dictionary data fails. Pin it here once so every child
# process (ruby scripts, emacs org-lint, the test task) inherits it and no
# caller has to export LANG manually.
ENV['LANG'] = 'en_US.UTF-8' unless ENV['LANG'].to_s.match?(/UTF-8/i)
Encoding.default_external = Encoding::UTF_8

RUBY = RbConfig.ruby
ORG_LINT_EXPRESSION = <<~ELISP.lines.join(' ')
  (progn
    (require 'org)
    (let ((failed nil))
      (dolist (path command-line-args-left)
        (with-current-buffer (find-file-noselect path)
          (let ((issues (org-lint)))
            (when issues
              (princ (format "%s\\n" path))
              (prin1 issues)
              (princ "\\n")
              (setq failed t)))))
      (kill-emacs (if failed 1 0))))
ELISP

def lint_org_files(paths)
  sh 'emacs', '--batch', '--eval', ORG_LINT_EXPRESSION, *paths
end

namespace :sources do
  desc 'Extract exact JMdict matches: rake "sources:jmdict[青,あお]"'
  task :jmdict, %i[written reading ent_seq] do |_task, args|
    command = [RUBY, 'scripts/extract_jmdict.rb']
    command += ['--written', args[:written]] if args[:written]
    command += ['--reading', args[:reading]] if args[:reading]
    command += ['--id', args[:ent_seq]] if args[:ent_seq]
    sh(*command)
  end

  desc 'Extract exact Warodai matches: rake "sources:warodai[青,あお]"'
  task :warodai, %i[written reading card_id] do |_task, args|
    command = [RUBY, 'scripts/extract_warodai.rb']
    command += ['--written', args[:written]] if args[:written]
    command += ['--reading', args[:reading]] if args[:reading]
    command += ['--id', args[:card_id]] if args[:card_id]
    sh(*command)
  end

  desc 'Create a combined JMdict/Warodai dossier: rake "sources:word[青,あお]"'
  task :word, %i[written reading] do |_task, args|
    written = args.fetch(:written)
    reading = args[:reading] || written
    sh RUBY, 'scripts/extract_word.rb', '--written', written, '--reading', reading
  end

  desc 'Create an ignored source dossier from one N5 row: rake "sources:n5[2]"'
  task :n5, [:source_order] do |_task, args|
    abort 'Provide an N5 source_order.' unless args[:source_order]

    sh RUBY, 'scripts/extract_word.rb', '--level', 'n5', '--source-order', args[:source_order]
  end

  desc 'Create dossiers for a range of N5 rows in one pass: rake "sources:n5_batch[103,125]"'
  task :n5_batch, %i[from to] do |_task, args|
    abort 'Provide from and to N5 source_orders.' unless args[:from] && args[:to]

    sh RUBY, 'scripts/extract_n5_batch.rb', '--from', args[:from], '--to', args[:to]
  end

  desc 'Create an ignored source dossier from one N4 row: rake "sources:n4[2]"'
  task :n4, [:source_order] do |_task, args|
    abort 'Provide an N4 source_order.' unless args[:source_order]

    sh RUBY, 'scripts/extract_word.rb', '--level', 'n4', '--source-order', args[:source_order]
  end

  desc 'Create dossiers for a range of N4 rows in one pass: rake "sources:n4_batch[1,20]"'
  task :n4_batch, %i[from to] do |_task, args|
    abort 'Provide from and to N4 source_orders.' unless args[:from] && args[:to]

    sh RUBY, 'scripts/extract_n4_batch.rb', '--from', args[:from], '--to', args[:to]
  end
end

namespace :entries do
  desc 'Migrate one entry path, or all entries when PATH is omitted, from schema v1 to v2'
  task :migrate_v2, [:path] do |_task, args|
    paths = args[:path] ? [args[:path]] : Dir['entries/*/*.org'].sort
    sh RUBY, 'scripts/migrate_schema_v2.rb', *paths
  end

  desc 'Scaffold a complete v2 entry from an N5/N4/N3 queue row: rake "entries:scaffold[1,ai,n3]"'
  task :scaffold, %i[source_order romaji level] do |_task, args|
    abort 'Provide source_order and romaji.' unless args[:source_order] && args[:romaji]
    args.with_defaults(level: 'n5')
    abort 'Level must be n5, n4, or n3.' unless %w[n5 n4 n3].include?(args[:level])

    sh RUBY, 'scripts/scaffold_entry.rb', '--level', args[:level], '--source-order', args[:source_order], '--romaji', args[:romaji]
  end

  desc 'Import Kanjium pitch accents into every entry (KANJIUM_ACCENTS_PATH overrides sources/kanjium/accents.txt)'
  task :import_accents do
    sh RUBY, 'scripts/import_kanjium_accents.rb'
  end

  desc 'Report entries whose Kanjium accents are out of date, without writing'
  task :check_accents do
    sh RUBY, 'scripts/import_kanjium_accents.rb', '--check'
  end
end

namespace :fingerprints do
  desc 'Re-derive sense fingerprints from the JMdict archive on disk: rake "fingerprints:refresh[entries/1381/1381380-ao.org]"'
  task :refresh, [:path] do |_task, args|
    command = [RUBY, 'scripts/refresh_fingerprints.rb']
    command << args[:path] if args[:path]
    sh(*command)
  end

  desc 'Report fingerprint drift against the JMdict archive without writing'
  task :check do
    sh RUBY, 'scripts/refresh_fingerprints.rb', '--check'
  end
end

namespace :org do
  desc 'Run Emacs org-lint on every tracked dictionary Org file'
  task :lint do
    lint_org_files(Dir['entries/*/*.org'].sort)
  end
end

namespace :export do
  desc 'Export a private static HTML comparison dictionary: rake "export:html[build/dictionary.html]"'
  task :html, [:output] do |_task, args|
    args.with_defaults(output: 'build/dictionary.html')
    sh RUBY, 'scripts/export_static_html.rb', '--output', args[:output]
  end

  desc 'Export the rich learner SQLite database: rake "export:rich[build/jibiki.sqlite,base_db_path]"'
  task :rich, %i[output base] do |_task, args|
    args.with_defaults(output: 'build/jibiki.sqlite')
    command = [RUBY, 'scripts/export_rich_db.rb', '--output', args[:output]]
    command += ['--base', args[:base]] if args[:base]
    sh(*command)
  end

  desc 'Export the Houhou overlay DB: rake "export:overlay[base_db_path,output,base_overlay_path]"'
  task :overlay, %i[base output base_overlay] do |_task, args|
    abort 'Provide base KanjiDatabase.sqlite path as first argument.' unless args[:base]
    args.with_defaults(output: 'build/DictionaryTranslations.sqlite')
    command = [RUBY, 'scripts/export_houhou_overlay.rb',
               '--base', args[:base],
               '--output', args[:output]]
    command += ['--base-overlay', args[:base_overlay]] if args[:base_overlay]
    sh(*command)
  end

  desc 'Export both rich DB and overlay: rake "export:all[base_db_path]"'
  task :all, %i[base base_overlay] do |_task, args|
    abort 'Provide base KanjiDatabase.sqlite path as first argument.' unless args[:base]
    Rake::Task['export:rich'].invoke(nil, args[:base])
    Rake::Task['export:overlay'].invoke(args[:base], nil, args[:base_overlay])
  end
end

namespace :doctor do
  desc 'Generate HTML doctor report: rake "doctor:report[build/doctor_report.html]"'
  task :report, [:output] do |_task, args|
    args.with_defaults(output: 'build/doctor_report.html')
    sh(RUBY, 'scripts/doctor.rb', '--report', args[:output]) { |_ok, _res| true }
  end
end

Rake::TestTask.new(:test) do |task|
  task.libs << 'test'
  task.pattern = 'test/**/*_test.rb'
end

# The two tests that parse every entry take about a minute and grow with the
# corpus. The per-batch loop runs `test:fast`; `rake test` (CI, before a PR)
# still runs everything.
CORPUS_TESTS = %w[test/org_entry_corpus_smoke_test.rb test/org_entry_patch_corpus_test.rb].freeze

namespace :test do
  Rake::TestTask.new(:fast) do |task|
    task.description = 'Run the test suite without the corpus-wide tests'
    task.libs << 'test'
    task.test_files = FileList['test/**/*_test.rb'].exclude(*CORPUS_TESTS)
  end
end

namespace :translit do
  # The yanagi gem ships transliteration policy only. Corpus-derived data (the
  # lexicon, which carries each term's language of origin) is generated from
  # the meijin glossary into tmp/, and yanagi reads it via YANAGI_DATA_DIR.
  TRANSLIT_DATA_DIR = File.expand_path('tmp/yanagi', __dir__)
  MEIJIN_GLOSSARY = File.expand_path('../meijin/books/meijin/glossary.org', __dir__)

  desc 'Build the transliteration lexicon from the meijin glossary'
  task :lexicon do
    unless File.exist?(MEIJIN_GLOSSARY)
      puts "[skip] meijin glossary not found at #{MEIJIN_GLOSSARY}"
      next
    end

    mkdir_p TRANSLIT_DATA_DIR
    sh({ 'YANAGI_DATA_DIR' => TRANSLIT_DATA_DIR },
       'bundle', 'exec', 'yanagi', 'lexicon', 'build', '--glossary', MEIJIN_GLOSSARY)
  end

  desc 'Verify the transliteration rules against the meijin gold glossary'
  task gold: :lexicon do
    unless File.exist?(MEIJIN_GLOSSARY)
      puts "[skip] meijin glossary not found at #{MEIJIN_GLOSSARY}"
      next
    end

    sh({ 'YANAGI_DATA_DIR' => TRANSLIT_DATA_DIR },
       'bundle', 'exec', 'yanagi', 'verify-gold', MEIJIN_GLOSSARY)
  end

  desc 'Check the transliteration policy doc against the rules data'
  task :doc_sync do
    doc = File.expand_path('../meijin/shared/transliteration.md', __dir__)
    unless File.exist?(doc)
      puts "[skip] meijin transliteration doc not found at #{doc}"
      next
    end

    sh 'bundle', 'exec', 'yanagi', 'doc-sync', doc
  end
end

namespace :glossaries do
  desc 'Check the subject glossaries (glossaries/*.json): shape, transliteration, JMdict links'
  task :check do
    env = File.directory?(TRANSLIT_DATA_DIR) ? { 'YANAGI_DATA_DIR' => TRANSLIT_DATA_DIR } : {}
    sh env, RUBY, 'scripts/check_glossary.rb'
  end

  desc 'Rebuild a glossary from its edited copy: rake "glossaries:import[../japan_dojo_games/apps/main/src/content/shogi/vocabulary.json]" (add ",go" or ",mahjong" for the other games)'
  task :import, %i[vocabulary domain] do |_task, args|
    sh RUBY, 'scripts/import_glossary.rb', '--domain', args.fetch(:domain, 'shogi'), args.fetch(:vocabulary)
  end
end

desc 'Test extractors, validate entries, Org-lint files, and check transliteration'
task default: [:test, 'entries:validate', 'org:lint', :doctor, 'translit:gold', 'glossaries:check']

namespace :jmdict do
  desc 'Build the JMdict lookup index for sources/jmdict/JMdict.xml.gz (once per archive; minutes, all cores)'
  task :index do
    require_relative 'lib/dictionary_sources/jmdict'
    archive = ENV.fetch('JMDICT_PATH', File.join(__dir__, 'sources', 'jmdict', 'JMdict.xml.gz'))
    existing = DictionarySources::JmdictIndex.open(archive)
    if existing && !ENV['FORCE']
      puts "JMdict index is current: #{existing.path}"
    else
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      path = DictionarySources::Jmdict.new(archive).write_index
      puts format('Wrote %<path>s in %<secs>.1fs', path: path, secs: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
    end
  end
end

namespace :jb do
  JB_DIR = File.join(__dir__, 'tools', 'jb')

  desc 'Compile the jb CLI with Spinel into tools/jb/build/bin/jb (needs spin on PATH)'
  task :build do
    # spin judges staleness by tools/jb alone and would keep a binary that
    # predates an edit to lib/, so always rebuild from scratch.
    rm_f File.join(JB_DIR, 'build', 'bin', 'jb')
    Dir.chdir(JB_DIR) { sh 'spin', 'build', 'jb' }
  end

  desc "Run jb's checks under CRuby, then (when spin is on PATH) the compiled parity gate"
  task :test do
    sh RUBY, '-w', File.join(JB_DIR, 'bin', 'test.rb')
    if system('command -v spin >/dev/null 2>&1')
      # Spinel also caches test executables without noticing edits to lib/.
      Dir.glob(File.join(JB_DIR, 'build', 'test', '*')).each do |path|
        rm_f path if File.file?(path) && File.executable?(path)
      end
      Dir.chdir(JB_DIR) { sh 'spin', 'test' }
    else
      puts 'spin is not on PATH: skipped the compiled parity gate'
    end
  end
end

namespace :kanji do
  desc 'Audit kanji draft transliteration and coverage with Yanagi (advisory JSON)'
  task :audit do
    sh RUBY, 'scripts/audit_kanji_drafts.rb'
  end

  desc 'Validate canonical kanji records and source fingerprints'
  task :validate do
    sh RUBY, 'scripts/validate_kanji.rb'
  end
end
