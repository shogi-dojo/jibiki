# Japanese–Ukrainian Org dictionary

An Org-first Japanese–Ukrainian learner dictionary. JMdict supplies stable
entry identity and structured Japanese/English metadata; Ukrainian glosses,
notes, and examples are authored independently. Ruby scripts make source
lookup, extraction, fingerprinting, validation, and Org linting reproducible.

**Use it online:** the dictionary is live at <https://jibiki.japan-dojo.com/>,
where you can search entries right away without installing anything.

This dictionary uses the JMdict dictionary file, copyright James William Breen
and The [Electronic Dictionary Research and Development Group](https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project),
used under CC BY-SA 4.0. Tokyo pitch accents come from
[Kanjium](https://github.com/mifunetoshiro/kanjium) (CC BY-SA 4.0); see
`NOTICE`.

## Requirements

- Ruby with Bundler (run `bundle install` to install dependencies)
- Emacs for the `org-lint` task
- optionally [Spinel](https://github.com/matz/spinel), to compile the `jb` loop
  CLI into a native binary (see `tools/jb/DEVELOPING.md`)
- ignored local sources (`ruby scripts/setup_sources.rb` fetches JMdict, Warodai
  and Kanjium):
  - `sources/jmdict/JMdict.xml.gz`
  - `sources/warodai/`
  - `sources/jlpt-n5/wiktionary-n5.tsv`
  - `sources/kanjium/accents.txt` (only for `rake entries:import_accents`)

Run `rake -T` to list the supported workflow.

## Prepare one N5 word

Use the queue's `source_order`; do not search or parse the source files by hand:

```sh
rake "sources:n5[3]"
```

This writes an ignored dossier such as
`tmp/source-extracts/n5-000003.json`. The dossier contains:

- the exact N5 candidate row;
- exact JMdict matches with entry IDs, forms, readings, restrictions,
  priorities, senses, tags, multilingual glosses, and source fingerprints;
- `sense_indexes_by_language`, which identifies the English semantic senses
  and any Russian reference senses;
- exact Warodai header metadata and body lines for private comparison;
- archive/file checksums for reconciliation.

JMdict is authoritative (CC BY-SA 4.0; see `NOTICE`). A normal candidate must
resolve to exactly one JMdict entry before authoring begins. Warodai is
CC BY-NC-ND 3.0 and is exposed only for local read-only comparison: never copy,
translate, adapt, commit, or publish its text — the NoDerivatives term makes a
translation an infringing adaptation. Generated dossiers mix JMdict and Warodai
material, so they remain under ignored `tmp/` and are never committed.

For direct diagnostics:

```sh
rake "sources:jmdict[青,あお]"
rake "sources:warodai[青,あお]"
rake "sources:word[青,あお]"
ruby scripts/extract_jmdict.rb --id 1381380
ruby scripts/extract_warodai.rb --id 005-14-12
```

The source paths can be overridden with `JMDICT_PATH`, `WARODAI_PATH`, and
`N5_PATH` without editing repository files.

## Scaffold, author, and validate an entry

Follow `docs/org-format.md` for the schema (currently schema version 2). Use
`PROGRESS.md` to see the current queue coverage and editorial maturity, and
update its row whenever an entry advances.

Scaffold a complete entry from one N5 queue row instead of writing Org by
hand or reaching for a one-off script:

```sh
rake "entries:scaffold[299,juu]"
```

This reads the same dossier sources as `rake sources:n5[N]` (JMdict plus the
N5 queue row) and writes a full `entries/<dir>/<id>-<romaji>.org`: every
derived section (forms, senses, POS, English glosses, Russian reference,
fingerprints, `LEARNER_PRIORITY`) is filled in, and every authored slot
(Ukrainian gloss, learner note, example) is pre-filled with the exact
placeholder text the validator rejects — the gate stays red until the
placeholders are replaced with genuine content. It refuses to overwrite an
existing entry file. The `--romaji` value is chosen the same way it always
has been: a human picks the filename's Modified Hepburn romanization: there
is no automated transliterator.

For an external candidate queue, pass a JSON array of objects (or a single
object) to the CLI. A record supplies `jmdict_id` (or `ent_seq`), `written`
(or `title`), `reading`, and `romaji`; an ID or spelling/reading is required.
When supplied together, the ID, spelling, and reading must match the same
JMdict entry. The ID may be text or a positive integer; other identity fields
and romaji must be nonempty text.

```sh
ruby scripts/scaffold_entry.rb --queue-file /tmp/n1-candidates.json --entry-index 0 --output /tmp/entry.org
```

Choose exactly one selector: `--entry-index` (zero-based), `--source-order`,
or `--jmdict-id`. A single-record queue needs no selector. For source order,
`source_order` takes precedence over `order`, then `source_row`; duplicate
matches are rejected. `--romaji` can override the queue's filename spelling
and accepts lowercase ASCII letters followed by optional digits. `--output`
writes an Org file and still refuses to overwrite an existing file.

The intended flow is **scaffold → author payload → validate**, one agent, one
pass, rather than generating many entries up front and backfilling debt
later. Batch size guidance is therefore ~10 words authored to completion
rather than 20 scaffolded with placeholders left in.

For BCCWJ batches, `scripts/select_bccwj.rb` selects candidates against the
indexed JMdict/Warodai caches (writing `sources.json` and optional transient
batch dossiers under `tmp/`), and `scripts/render_batch.rb` renders one
authored JSON batch payload through `scaffold_entry.rb`'s canonical schema v2
formatter before running `jb check` / `jb commit`:

```sh
ruby scripts/select_bccwj.rb --min-rank 41697 --limit 100 --output tmp/bccwj-sources.json --dossier-dir tmp/bccwj-dossiers
ruby scripts/render_batch.rb --sources tmp/bccwj-sources.json --batch 1 --payload tmp/bccwj-batch-01.json
```

Once the BCCWJ pool runs out, `scripts/select_jmdict.rb` takes over with the
same options and candidate rows: every JMdict entry in a fixed learner
priority order (priority tags, then Warodai coverage, then the rest;
names, archaic-only words, numerals and specialised words skipped).
`scripts/select_jmdict.rb --common` instead lists every word with a priority tag
that still has no entry, of any kind; run it before each cycle. Both selectors
read `tmp/jmdict_cache.sqlite`, built by `scripts/build_jmdict_cache.rb`. `--narrow` lists
the specialised words, names and archaic words, which become short entries.

When EDRDG revises a sense, the stored fingerprints for that entry stop
matching. Re-derive them from the archive on disk rather than copying hashes out
of a CI log:

```sh
rake fingerprints:check                                  # report drift, write nothing
rake fingerprints:refresh                                # rewrite the whole corpus
rake "fingerprints:refresh[entries/1381/1381380-ao.org]" # or one entry
```

This rewrites only `SOURCE_FINGERPRINT` and the archive-hash header. The derived
sections are left alone, so review any entry it reports against JMdict.

Validate, lint, or check entries with:

```sh
rake "entries:validate[entries/1381/1381380-ao.org]"     # several paths: space-separated in the brackets
rake "entries:lint[entries/1381/1381380-ao.org]"         # jb's native org-lint checkers
rake "entries:check[entries/1381/1381380-ao.org]"        # validate + doctor + lint (YANAGI=1, EMACS=1 add more)
rake "doctor:entry[entries/1381/1381380-ao.org]"         # health score and findings for one entry
```

Run the full local quality gate with:

```sh
rake
```

The default task runs the tests, validates all entries against the local JMdict
archive, runs Emacs `org-lint` on every entry, runs the corpus doctor, and
checks the transliteration gold set.

## The jb loop CLI

`jb` (`tools/jb`) runs the per-batch steps of adding words in one process. It
is plain Ruby with no gems, so it runs under CRuby as `ruby tools/jb/bin/jb.rb`
and compiles with [Spinel](https://github.com/matz/spinel) into a native binary
that starts in milliseconds. `jb --help` prints the overview, and
`jb help <command>` (or `jb <command> --help`) prints the full reference for one
command: its options, output, exit codes, and an example.

### Setup

```sh
rake jmdict:index              # once per JMdict archive: ~1.5 min on all cores, writes tmp/cache/
tools/jb/install/install.sh    # ~/.local/bin/jb: native if `spin` is on PATH, else a CRuby shim
```

The index holds each JMdict sense's fingerprint and gloss languages, which is
everything the validator and doctor read from JMdict. It is named after the
archive's SHA-256, so rerun `rake jmdict:index` after downloading a new
archive. Without an index, `jb` exits 3 and says so, and
`scripts/validate_entry.rb` falls back to scanning the archive, which takes
seconds per run. To build the native binary, see `tools/jb/DEVELOPING.md`
(Spinel is built from source; `rake jb:build`, `rake jb:test`). Without
Spinel, everything works the same through CRuby, just more slowly.

### Per batch (~10 authored entries)

Run these from the repository root, with the batch's entry paths in place of
`<paths>`:

1. `jb check --yanagi <paths>` runs validate, doctor and lint, plus the yanagi
   transliteration audit. Fix what it reports and rerun until it exits 0. Each
   failing step's full output follows the summary lines.
2. `jb commit <paths>` makes one commit per entry, in the order given, titled
   `feat: add <#+TITLE> vocabulary entry`. It refuses to start if anything is
   already staged. Run it only after `jb check` passes.
3. `jb checkpoint --sources tmp/<set>-sources.json --baseline tmp/<set>-baseline --ledger docs/<set-ledger>.tsv [--ledger ...] --set-names <Name>,... --date <YYYY-MM-DD>`
   fills each ledger's `add_commit` column, rewrites the set's PROGRESS.md
   section, and writes the state file. It finds the commits with one `git log`.
4. `rake test:fast` runs everything except the two corpus-wide tests (about
   20 s, against about 80 s for the full suite).

Before opening a pull request, run the full `rake test`. Running `rake` also
covers Emacs org-lint and the whole corpus.

### Commands

| command | what it does | fails (exit 2) when |
|---|---|---|
| `jb check [--yanagi] [--emacs] <paths>` | validate + doctor + lint; `--yanagi` adds the transliteration audit, `--emacs` adds Emacs org-lint | any step fails |
| `jb validate [--json] <paths>` | the validator, same output as `scripts/validate_entry.rb` | any entry is invalid |
| `jb doctor [--json] [--with-jmdict] <paths>` | health scores and editorial findings | any finding is an error |
| `jb lint [--json] <paths>` | org-lint's checkers for entry files, same names, lines and messages as Emacs | any finding |
| `jb commit [--dry-run] [--template T] <paths>` | one commit per entry | something is staged, or git refuses |
| `jb checkpoint --sources F --baseline B --ledger P...` | ledgers, PROGRESS.md section, state file | the commits don't match the selection order |
| `jb jmdict <ids>` | the indexed senses (fingerprints) of JMdict entries, as JSON | an id is unknown |

Every command exits 0 on success, 1 on a usage error, 2 when it found problems,
and 3 when the JMdict index is missing (run `rake jmdict:index`).

### Rake tasks on jb

The common rake tasks run `jb`:

- `entries:validate`, `entries:lint`, `entries:check`, `entries:commit`
- `doctor`, `doctor:entry`
- `jmdict:lookup`

They use `tools/jb/build/bin/jb` when it is newer than every source file, and
fall back to CRuby otherwise. `JB=/path/to/jb` picks a binary explicitly.
Corpus-wide runs pass the entries to `jb` in batches of `JB_BATCH` paths (1000
by default), one process per batch, so peak memory stays around 30 MB however
large the corpus grows. `rake org:lint` still runs Emacs over every entry.

`scripts/bench_loop.sh <label>` measures every loop step (wall time, CPU, peak
memory, page faults) into `build/bench/<label>-<date>.md`.

## The authoring loop

`scripts/author_cycle.rb` adds a whole set of words with no agent in the loop.
A model writes only the content (a Ukrainian gloss and learner note per
English sense, and three graded examples with translations and readings) in a
compact line format, one call per batch of 25 words. Everything else is
mechanical: selection, rendering, IDs, `jb check`, one commit per word, the
ledgers and PROGRESS.md, and the Kanjium accents.

```sh
ruby scripts/author_cycle.rb --tag n10k-500ab --next 500   # or --min-rank N --limit N
ruby scripts/author_cycle.rb --tag n10k-500ac --source jmdict --next 500
ruby scripts/author_cycle.rb --ranks 41001-41730           # one of several parallel cycles
```

Each batch is checked in memory before anything is written, with the same
gates `jb check` runs plus a few style checks. A word that fails is asked for
again with its error messages, up to `--max-retries` times; the words that
passed are kept. If a word still fails, the run stops and names the payload to
fix by hand; rerun the same command to resume. MeCab, when installed
(`brew install mecab mecab-ipadic`), cross-checks every example reading, and
`tmp/<tag>/reading-flags.jsonl` lists the disagreements for review.
`scripts/review_senses.rb tmp/<tag>` then asks the model, without the answer,
which sense each example shows, and lists those that miss the main one.

`tmp/<tag>/` keeps every prompt and reply, the payloads, and `usage.tsv` (one
row per model call: time, tokens, cost). `--no-commit` renders into
`tmp/<tag>/entries` and only checks; `--replay` reruns from the saved replies
and calls the model only for a reply that is missing, so replies written
elsewhere (say, by hand in the Antigravity app) can be dropped in as
`reply-NN-1.txt`. `--offline` never calls the model: it writes the prompts still
unanswered and stops.

The model is called through ACP (`lib/acp_client.rb`) with the agent's own
system prompt and tools turned off where the agent allows it. The default is
Gemini 4 Hydrogen (high) through the Antigravity ACP server
(`~/.local/share/agy-acp-server/agy_acp_server.par`, or `AGY_ACP_SERVER`).
Claude (`npm i -g @agentclientprotocol/claude-agent-acp`) and Codex
(`npm i -g @agentclientprotocol/codex-acp`) work too:

```sh
ruby scripts/acp_models.rb codex --home ~/.codex-multi-2   # list models and options
ruby scripts/author_cycle.rb --tag … --provider claude --model sonnet --home ~/.claude-2
ruby scripts/author_cycle.rb --tag … --account 2   # another Google account
```

`--home DIR` picks the account for every provider. Antigravity accounts also
have names: `--account main` (the default, `~/.gemini`, token in the
Keychain) or `--account NAME` (`~/.gemini-acp-NAME`). A named account runs
the server with `GEMINI_HOME` set to its dir and `AGY_ACP_FORCE_FILE_STORAGE=1`,
so its sign-in is kept in `antigravity-acp/acp_token.json` there; without that,
every account would share the server's one Keychain item. The server's sign-in
is its own, separate from the Antigravity app's.

```sh
ruby scripts/acp_models.rb --accounts                 # list accounts, sign-in state
ruby scripts/acp_models.rb --account 2 antigravity    # create/sign in account 2
```

`docs/authoring-model-benchmark.md` compares the models;
`scripts/bench_models.rb` reruns that comparison. `docs/adding-words.md` is the
step-by-step guide for an agent running a cycle.

## Web contributions

Members of the Jibiki website can propose edits that moderators approve. These
edits reach this repository as daily bot pull requests from `contrib/*` branches.
[docs/web-contributions.md](docs/web-contributions.md) describes the flow, the
`dojo:<handle>` contributor IDs, and the `OrgEntry::Patch` /
`EntryValidator.validate_text` library calls behind it.

## Export

The corpus can be exported to two SQLite databases and one private HTML QA page.
All outputs are written to the gitignored `build/` directory:

| File | Purpose |
|---|---|
| `build/jibiki.sqlite` | Rich learner DB with all parsed content (senses, glosses, examples, pitch accent, vocab mapping). |
| `build/DictionaryTranslations.sqlite` | Drop-in Houhou-SRS overlay (SchemaVersion 1, FTS4, Ukrainian/Russian glosses). |
| `build/dictionary.html` | Offline search and visual comparison of Ukrainian, Warodai, and English JMdict content. |

### Private HTML comparison dictionary

```sh
bundle exec rake export:html

# Optional output path; WARODAI_PATH may override the private source directory.
bundle exec rake "export:html[build/dictionary.html]"
```

The generated page is strictly a local editorial QA artifact. It embeds
verbatim Warodai text under CC BY-NC-ND 3.0 and must not be committed,
published, translated, adapted, or redistributed. It is a single offline HTML
file with inline styles, embedded data, and dependency-free JavaScript search.

### Rich learner database

```sh
bundle exec rake "export:rich[build/jibiki.sqlite]"

# With Houhou vocab mapping (optional):
bundle exec rake "export:rich[build/jibiki.sqlite,/path/to/KanjiDatabase.sqlite]"
```

### Houhou overlay

```sh
# Ukrainian-only:
bundle exec rake "export:overlay[/path/to/KanjiDatabase.sqlite]"

# With merged Russian rows from an existing overlay:
bundle exec rake "export:overlay[/path/to/KanjiDatabase.sqlite,build/DictionaryTranslations.sqlite,/path/to/donor/DictionaryTranslations.sqlite]"
```

### Both at once

```sh
bundle exec rake "export:all[/path/to/KanjiDatabase.sqlite]"
```

See [`docs/export-formats.md`](docs/export-formats.md) for full schema documentation and
[`docs/houhou-integration.md`](docs/houhou-integration.md) for Android-app integration notes.

## Repository layout

- `PROGRESS.md` — merge-oriented inventory and editorial maturity ledger
- `entries/` — canonical authored Org dictionary entries
- `glossaries/` — subject glossaries (the shogi terms), linked to entries; see `docs/glossaries.md`
- `lib/dictionary_sources/` — reusable source readers and parsers
- `scripts/` — command-line extraction and validation tools
- `tools/jb/` — the `jb` loop CLI (Spinel-compilable; see `tools/jb/DEVELOPING.md`)
- `rakelib/` — rake tasks that run `jb`
- `lib/generated/` — tables generated from yanagi and Ruby's Unicode data (`scripts/gen_*.rb`)
- `docs/` — durable schema, export, integration, and transliteration policies
- `assets/` — ignored locally generated media and manifests
- `sources/` — ignored upstream inputs
- `tmp/source-extracts/` — ignored private source dossiers
- `tmp/cache/` — ignored JMdict index built by `rake jmdict:index`

## Licensing

Two licences apply; see `LICENSE` for the full terms and `NOTICE` for
third-party attribution and provenance.

- **Code** (`scripts/`, `lib/`, `Rakefile`, `test/`) — MIT.
- **Dictionary content** (`entries/`, `glossaries/`, `docs/`) — CC BY-SA 4.0.

Entries are derived from JMdict, which is CC BY-SA 4.0, so ShareAlike applies
to the dictionary content: redistributions and adaptations must stay under
CC BY-SA 4.0 and must preserve the attribution in `NOTICE`. Commercial use is
permitted under both licences.

If you build an application on this data, EDRDG asks that the JMdict
acknowledgement appear **in the application itself**, not only in a repository
or launch page. Carry the JMdict section of `NOTICE` into your product.

Upstream sources in `sources/` are third-party works, are excluded from this
repository, and are not licensed here. Warodai in particular is CC BY-NC-ND
3.0: no Warodai text is present in this repository, and its content must not
be copied, translated, or published as part of this project.

## Subject glossaries

`glossaries/` holds the Japan Dojo glossaries of the club's games: 1,080 shogi
terms (`shogi.json`), 430 go terms (`go.json`) and 489 riichi mahjong terms
(`mahjong.json`), each linked to its JMdict entry and the senses of its subject
where JMdict has them. They are generated from the copies the apps edit with
`rake glossaries:import[...]` and checked by `rake glossaries:check`; see
[docs/glossaries.md](docs/glossaries.md).

## Kanji records

Character metadata, stroke sources and Ukrainian draft meanings are described in
[docs/kanji.md](docs/kanji.md). Run `bundle exec rake kanji:validate` and
`ruby scripts/kanji_drafts.rb coverage` to validate the corpus and distinguish drafts from source gaps.
