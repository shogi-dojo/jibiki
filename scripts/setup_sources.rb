#!/usr/bin/env ruby
# frozen_string_literal: true

# Fetches what a word cycle needs into a clean clone and builds its caches:
#
#   ruby scripts/setup_sources.rb
#
#   sources/jmdict/JMdict.xml.gz   the archive .github/jmdict-pin.env names
#   sources/warodai/               Warodai at a fixed commit
#   sources/kanjium/accents.txt    Kanjium pitch accents at a fixed commit
#   tmp/jmdict_cache.sqlite        selection cache (lib/jmdict_cache.rb)
#   tmp/warodai_cache.sqlite       selection cache (lib/warodai_cache.rb)
#   tmp/cache/                     the JMdict lookup index `jb check` reads
#
# Everything is checked against a fixed digest, because JMdict ranks
# (author_cycle.rb --ranks) agree between machines only when the sources do.
# Run it again at any time: it does only what is missing or out of date. All of it is
# git-ignored. Warodai is CC BY-NC-ND: never commit or publish its text.

require 'digest'
require 'etc'
require 'fileutils'
require 'sqlite3'
require 'tmpdir'
require_relative '../lib/bccwj_batch'
require_relative '../lib/dictionary_sources/jmdict'
require_relative '../lib/jmdict_cache'
require_relative '../lib/warodai_cache'

ROOT = File.expand_path('..', __dir__)
REPOSITORY = 'https://github.com/shogi-dojo/jibiki'
WARODAI_COMMIT = '96f796e6a5f7d37f84bca65e0760258fede036b1'
WARODAI_CARDS_SHA256 = 'b5a0aa85a8c51f72d7bab1e2ffc404d1b89271beeb185edc3c3cb6c2e8eab89b'
KANJIUM_COMMIT = '8a0cdaa16d64a281a2048de2eee2ec5e3a440fa6'
KANJIUM_SHA256 = '8bd0dd127dab32ceec94cb03ab1ba6b68858ea73421dfa1731af2f373deb4f20'

def download(url, path)
  FileUtils.mkdir_p(File.dirname(path))
  puts "download #{url}"
  system('curl', '-fsSL', '--retry', '3', '-o', path, url) || abort("Download failed: #{url}")
end

# Leaves a file that does not match alone: it may be there on purpose.
def fetch_file(url, path, sha256)
  unless File.exist?(path)
    download(url, "#{path}.partial")
    actual = Digest::SHA256.file("#{path}.partial").hexdigest
    abort "#{url} has SHA-256 #{actual}, expected #{sha256}." unless actual == sha256
    File.rename("#{path}.partial", path)
  end
  return if Digest::SHA256.file(path).hexdigest == sha256

  abort "#{path} is not the expected version. Move it away and run this again."
end

def fetch_warodai(root)
  unless Dir.exist?(root)
    FileUtils.mkdir_p(File.dirname(root))
    Dir.mktmpdir('.warodai', File.dirname(root)) do |dir|
      archive = File.join(dir, 'warodai.tar.gz')
      download("https://codeload.github.com/WarodaiProject/warodai-source/tar.gz/#{WARODAI_COMMIT}", archive)
      system('tar', '-xzf', archive, '-C', dir) || abort('Could not unpack Warodai.')
      File.rename(File.join(dir, "warodai-source-#{WARODAI_COMMIT}"), root)
    end
  end
  return if DictionarySources::Warodai.new(root).cards_sha256 == WARODAI_CARDS_SHA256

  abort "#{root} is not Warodai at #{WARODAI_COMMIT[0, 12]}. Move it away and run this again."
end

def jmdict_cache_current?(path, sha256)
  return false unless File.exist?(path)

  db = SQLite3::Database.new(path, readonly: true)
  JmdictCache.current?(db) && db.get_first_value("SELECT value FROM meta WHERE key = 'sha256'") == sha256
ensure
  db&.close
end

def step(label)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  yield
  puts format('%<label>s (%<seconds>.0f s)', label:, seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
end

Dir.chdir(ROOT)
pin = File.read('.github/jmdict-pin.env').scan(/^(JMDICT_\w+)=(\S+)$/).to_h
jmdict_sha = pin.fetch('JMDICT_SHA256')
jmdict_path = BccwjBatch::DEFAULT_JMDICT_PATH
fetch_file("#{REPOSITORY}/releases/download/#{pin.fetch('JMDICT_RELEASE_TAG')}/JMdict.xml.gz", jmdict_path, jmdict_sha)
fetch_file("https://raw.githubusercontent.com/mifunetoshiro/kanjium/#{KANJIUM_COMMIT}/data/source_files/raw/accents.txt",
           'sources/kanjium/accents.txt', KANJIUM_SHA256)
fetch_warodai('sources/warodai')

unless WarodaiCache.source_sha256(BccwjBatch::DEFAULT_WARODAI_CACHE) == WARODAI_CARDS_SHA256
  step(BccwjBatch::DEFAULT_WARODAI_CACHE) { WarodaiCache.build(path: BccwjBatch::DEFAULT_WARODAI_CACHE, root: 'sources/warodai') }
end
unless jmdict_cache_current?(BccwjBatch::DEFAULT_JMDICT_CACHE, jmdict_sha)
  # As scripts/build_jmdict_cache.rb does, but on every core: a cloud machine has few.
  step(BccwjBatch::DEFAULT_JMDICT_CACHE) do
    JmdictCache.build(path: BccwjBatch::DEFAULT_JMDICT_CACHE, archive: jmdict_path, workers: Etc.nprocessors)
  end
end
unless DictionarySources::JmdictIndex.open(jmdict_path)
  step('JMdict lookup index') { DictionarySources::Jmdict.new(jmdict_path).write_index }
end

missing = { 'mecab' => 'checks example readings', 'emacs' => 'org-lint in jb check' }
          .reject { |name, _| system("command -v #{name} > /dev/null 2>&1") }
missing.each { |name, use| warn "Not installed: #{name} (#{use})." }
puts 'Ready.'
