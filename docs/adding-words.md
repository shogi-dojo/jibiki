# Adding words

Step-by-step instructions for an agent (or a person) running a word cycle.
`README.md` describes the tools; this page says how to use them.

New vocabulary is added in cycles of 500 words (five sets of 100) by
`scripts/author_cycle.rb`. The script does all of it: selection, one model
call per 25 words, checks, retries, one commit per word, the ledgers,
PROGRESS.md and the pitch accents. **Do not write entries or payloads
yourself**; run the script and review what it reports.

## Before you start

- The git-ignored data (`sources/`, `tmp/jmdict_cache.sqlite`,
  `tmp/warodai_cache.sqlite`) lives in the main checkout. In a worktree, pass
  `--data-root <main checkout>`. After a JMdict update, or when a selector says
  the cache is out of date, rebuild it there with
  `bundle exec ruby scripts/build_jmdict_cache.rb`.
- The default model is Gemini 4 Hydrogen (high) through the Antigravity ACP
  server (`~/.local/share/agy-acp-server/agy_acp_server.par` or
  `AGY_ACP_SERVER`). The server has its own Google sign-in, separate from the
  Antigravity app's; the first run opens it in the browser. `--account NAME`
  runs another Google account (`ruby scripts/acp_models.rb --accounts` lists
  them; see the README).
- MeCab (`brew install mecab mecab-ipadic`) cross-checks example readings.
- Run Ruby with `LANG=en_US.UTF-8`.

## What to add next

The goal is all of JMdict, commonest words first. Work in this order:

1. **Common words that are missing.** Start every session with
   `--source common --next 500`. It selects each word with a JMdict priority
   tag that has no entry, numerals, dates, Latin-letter words and names
   included. `Nothing to add from this source.` means go to step 2.
2. **Everything else by priority**, with `--source jmdict --next 500`; the
   BCCWJ pool is spent. Full entries, with one example each past 70,000
   entries.
3. **Narrow terms and names last**, with `--source narrow --next 500`: field
   terms, rare and archaic words, names. They become short entries: a gloss for
   every sense, a note only where the gloss would puzzle, no example
   (`docs/org-format.md` §19.1). Start when step 2 selects nothing.

Wrong entries for common words cost readers more than missing rare ones. If you
find one while working, fix it in the same PR.

## The cycle

1. Branch from `main`: `feat/add-500-words-sets-<first>-<last>`. The first
   set number is the count of `docs/n10k-next100-*.tsv` ledgers plus one.
2. Run the cycle in the background:

   ```sh
   LANG=en_US.UTF-8 ruby scripts/author_cycle.rb --tag <branch-or-date> --source common --next 500
   ```

   It sends four model calls at once (`--parallel`, default 4) and still
   commits in source order. One call at a time took about 50 minutes per 500
   words; parallel calls use the same quota, only sooner.
   Pick `--source` as [What to add next](#what-to-add-next) says. The
   selectors skip words that already have entries. Keep the same
   `--tag` to resume: rerunning the same command picks up where it stopped.

   Each word gets three graded examples until `entries/` holds 70,000
   entries, then one everyday example, written as a `core` entry
   (`docs/org-format.md` §19.1). The count is decided per batch, so a cycle
   that crosses 70,000 switches at the next batch by itself; `--examples 1|3`
   overrides it for a whole new cycle.
3. If it stops with words still failing, read
   `tmp/<tag>/failures-NN.json`. Rerun to retry, or fix that word in
   `tmp/<tag>/batch-NN.json` and rerun.
4. Review `tmp/<tag>/reading-flags.jsonl`, where MeCab's reading of an
   example disagrees with the model's. Most flags are MeCab's own errors
   (日本 as にっぽん, 間 as ま, 一本 as いちほん, 二人 as ににん);
   `scripts/review_reading_flags.rb` drops the known ones and prints the rest
   as batch/item, model span, MeCab span and sentence:

   ```sh
   LANG=en_US.UTF-8 ruby scripts/review_reading_flags.rb tmp/<tag>/reading-flags.jsonl
   ```

   Add `--batches 18,23-40` to look at only some batches. Fix only real model
   misreadings, in the entry's `READING` line, then run
   `tools/jb/build/bin/jb check --yanagi --emacs <files>` and commit them
   together as `fix: correct example readings in sets <first>-<last>`.
5. Review the examples' meaning. The model sees each sentence without the
   answer and says which sense the word has in it:

   ```sh
   LANG=en_US.UTF-8 ruby scripts/review_senses.rb tmp/<tag>
   ```

   It prints the sentences that do not show the word's main sense (`0`: none
   of its senses). The reviewer errs too, so read each one; fix a wrong example
   in the entry and check it with `jb check` as in step 4.
   `--common 1-3000 tmp/<tag>` reviews finished entries instead, by JMdict
   priority. There a good sentence under the wrong sense moves to the right one,
   and the main sense gets a new example in its place.
6. Run `bundle exec rake test` and compare with `main`.
7. Open a PR titled `feat: add 500 BCCWJ vocabulary entries (Sets <first>-<last>)`
   (`JMdict` instead of `BCCWJ` for a `--source jmdict` cycle).
   Say in a few lines what the cycle took (time, retries, readings fixed),
   from `tmp/<tag>/usage.tsv`.

## Choosing the source

There are four selection sources. All write the same rows to
`tmp/<tag>/sources.json`, so the rest of the cycle is the same.

- **`common`** (`--source common`, `scripts/select_jmdict.rb --common`): every
  word with a JMdict priority tag that has no entry, commonest first. It reads
  the JMdict archive itself; the others skip numerals and names. Usually a short cycle.
- **`narrow`** (`--source narrow`, `scripts/select_jmdict.rb --narrow`): words
  without a priority tag whose every sense is specialised (a field tag such as
  comp or med, but not food), rare, archaic or a name; specialised words first,
  then names, then archaic ones. Words with a Warodai card stay in `jmdict` and
  get an example.
- **`bccwj`** (the default, `scripts/select_bccwj.rb`): BCCWJ frequency-list
  words, most frequent first, that have a JMdict entry and at least one
  Warodai card. Spent.
- **`jmdict`** (`--source jmdict`, `scripts/select_jmdict.rb`): every JMdict
  entry not yet in `entries/`, in a fixed order:
  1. words with a JMdict priority tag (news1, ichi1, spec1/2, gai1), by
     their nfXX frequency band;
  2. words with only news2, ichi2 or gai2;
  3. words with a Warodai card;
  4. the rest;
  5. specialised words with a Warodai card, and food.

  Ties go by JMdict id (the low ids are the original EDICT core). Names,
  archaic-only words (every sense arch or obs), numerals, marks and lemmas
  with digits are skipped. The `source_tags` ledger column records the tier
  (`JMdict priority`, `JMdict warodai`, …).

The BCCWJ pool is spent: `--source bccwj --next 500` now selects nothing. Do not
mix sources in one cycle.

`--source jmdict --next 500` takes the first 500 words of that order that have
no entry yet. Ranks are over the whole of JMdict, added words included.

`jb checkpoint` writes the PROGRESS.md paragraph from each set's
`source_name`: JMdict sets say they came from JMdict in priority order, not
from BCCWJ. `author_cycle.rb` runs `tools/jb/build/bin/jb` when it exists, so
after pulling this change run `rake jb:build` (or delete the binary) before
the first JMdict cycle; an older binary still writes the BCCWJ paragraph.

Many JMdict words have no Warodai card. The model then works from the
JMdict English senses alone; the checks are the same.

## Rules

- Commits are made by the script, in the repository's style. Add no AI
  attribution (no `Co-Authored-By` trailers) to commits or PRs.
- Stage files by name; never `git add -A`.
- Do not change the prompt, checks or default model as part of a cycle; that
  is a separate PR with a benchmark (`docs/authoring-model-benchmark.md`).

## Model and quota

Use the default, Gemini 4 Hydrogen (high): do not pass `--provider` or
`--model`. A 500-word cycle uses about 16 points of the Gemini 5-hour window
and 5 points of the week. To read the meters, open Antigravity → Settings →
Models and press the refresh button next to "Models & Usage" first. Only if the
Gemini quota is out and the cycle cannot wait for it, use a fallback from the
benchmark:

```sh
… --provider claude --model sonnet                    # Claude Sonnet 5.5
… --provider codex --model gpt-6.2-sol --home ~/.codex-multi-2
```
