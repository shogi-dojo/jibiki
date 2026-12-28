source "https://rubygems.org"

gem "minitest"
gem "rake"
gem "spin-off", "~> 0.12.1", require: "spinoff"
# force_ruby_platform: the precompiled native gems bundle a libsqlite3 built
# without FTS3/FTS4, which the Houhou overlay contract requires; building from
# source enables them.
gem "csv"
gem "rexml"
gem "sqlite3", "~> 2.0", force_ruby_platform: true

# Japanese->Ukrainian transliteration policy engine, shared with the meijin
# repo. Ships transliteration policy only; corpus-derived data (lexicon,
# native-Ukrainian allowlist) is supplied via YANAGI_DATA_DIR.
gem "yanagi", "~> 0.3.2", git: "https://github.com/shogi-dojo/yanagi.git", ref: "ed2226111babf742195bb4b6c2c2f85bd6961ae2"

# bin/lint
group :lint do
  gem "spin-lint", "~> 0.1", require: false
end
