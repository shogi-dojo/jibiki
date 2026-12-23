# Org format for the Japanese-Ukrainian dictionary

Status: schema version 2
Canonical encoding: UTF-8, Unicode NFC, LF line endings

This document defines the constrained Org Mode subset used for authored
dictionary entries. It is intentionally narrower than general Org Mode: files
must remain comfortable to edit in Emacs, but every meaningful value must also
round-trip through a strict Ruby parser without guesswork.

The format has two complementary layers:

1. A lossless JMdict layer preserves imported spellings, readings, senses,
   tags, restrictions, references, loanword sources, and English glosses.
2. A learner layer contains independently authored Ukrainian translations,
   explanations, collocations, examples, pronunciation data, and licensed
   media.

Do not translate or adapt Warodai or the Bondarenko-Hino PDF. They may be used
privately to compare coverage and editorial conventions only. Every published
Ukrainian text must have its own provenance.

## 1. Design principles

- One JMdict `entry` is one Org file.
- JMdict `ent_seq` is the permanent entry identity.
- Each repeated value is a separate list item or child heading.
- Imported data and authored data are visibly separate.
- Every authored enrichment has a stable local ID, author, source type, and
  licence.
- A Ukrainian translation is attached to one exact dictionary sense.
- Missing data is not fabricated. An empty optional section means “none
  recorded yet,” not “verified absent.”
- Binary audio and images are not embedded in Org. Org stores references and
  metadata; applications resolve the assets.
- Romaji is a search aid, never the authoritative pronunciation.
- Generated JSON, SQLite, indexes, search aliases, and app records are not
  edited by hand.

## 2. File location and filename

Use:

```text
entries/<ent_seq divided by 1000>/<ent_seq>-<romaji>.org
```

For JMdict entry `1464530`, whose primary reading is `にほんご`:

```text
entries/1464/1464530-nihongo.org
```

The numeric prefix is authoritative and unique. The romaji suffix is a
deterministic fuzzy-finder alias. A filename must still resolve correctly when
two entries have the same reading because their numeric IDs differ.

Filename romaji uses lowercase Modified Hepburn:

- Long vowels are expanded with ASCII letters: `とうきょう` -> `toukyou`.
- Syllabic `ん` is `n`; before a vowel or `y`, use an apostrophe in display
  romaji but remove punctuation in filenames: `しんよう` -> `shin'you` for
  display and `shinyou` in a filename.
- Small `っ` doubles the following consonant: `がっこう` -> `gakkou`.
- Particles do not receive pronunciation exceptions in filenames; transliterate
  their dictionary reading literally.
- Characters not covered by the transliterator cause validation failure rather
  than being silently removed.

Renaming the romaji suffix does not change entry identity. Links and databases
must use `JMDICT_ID`, not the path.

## 3. Allowed Org syntax

Entry files may contain only:

- file keywords in the form `#+KEY: value`;
- headings beginning with one or more `*` characters;
- property drawers immediately below their owning heading;
- unordered list items beginning with `- `;
- descriptive list items in the form `- LABEL :: value`;
- blank lines;
- comments beginning with `# `, outside drawers and value blocks.

Tables, source blocks, inline macros, tags, TODO keywords, footnotes, includes,
radio targets, and arbitrary drawers are not part of schema version 1.

Heading depth is semantic. A heading must not skip a level.

## 4. Text, whitespace, and escaping

- Files must be valid UTF-8 and normalized to NFC.
- Line endings must be LF.
- Leading and trailing whitespace in scalar values is forbidden.
- Tabs are forbidden in Org entries.
- A scalar value normally occupies one physical line.
- Literal `::` is allowed inside a descriptive-list value; only the first
  whitespace-delimited ` :: ` separates label from value.
- Empty list items are forbidden.
- Duplicate scalar properties in one drawer are forbidden.
- Repeated semantic values must use repeated list items, not repeated drawer
  keys and not comma-packed text.

Multiline prose uses a child heading with one or more paragraph list items:

```org
** Usage notes
- First paragraph.
- Second paragraph.
```

Each list item is one paragraph. A parser joins wrapped physical continuation
lines with a single space. A continuation line must be indented by two spaces.
Hard line breaks inside a value are not semantically significant.

## 5. File-level metadata

Every entry begins with these keywords in this order:

```org
#+TITLE: 日本語
#+JMDICT_ID: 1464530
#+SCHEMA_VERSION: 2
#+PRIMARY_READING: にほんご
#+ROMAJI: nihongo
#+ENTRY_STATUS: draft
#+QUALITY_PROFILE: enriched
#+JMDICT_SOURCE_SHA256: <64 lowercase hexadecimal characters>
```

Rules:

- `TITLE` is the preferred display form. Use the first JMdict written form; for
  a kana-only entry, use the primary reading.
- `JMDICT_ID` is the decimal `ent_seq` and must match the filename prefix.
- `SCHEMA_VERSION` is currently `2`.
- `PRIMARY_READING` selects one reading for display and filename generation.
- `ROMAJI` is generated from `PRIMARY_READING`, but is stored for convenient
  Emacs and shell searching. Validation must recompute it.
- `ENTRY_STATUS` is `untranslated`, `draft`, or `reviewed`.
- `QUALITY_PROFILE` is `core`, `learner`, `enriched`, or `gold`. It records the
  minimum editorial depth already achieved, not the intended future depth.
- `JMDICT_SOURCE_SHA256` identifies the complete imported JMdict archive an
  entry was last reconciled against. EDRDG regenerates JMdict daily and revises
  senses in place, so the corpus accumulates hashes from several archive
  generations and a sense fingerprint can go stale without anyone touching the
  entry. Two mechanisms keep that honest:

  - CI validates against the archive pinned in `.github/jmdict-pin.env`, not
    whatever upstream serves today, so a green corpus stays green. The pin is
    advanced only by the `JMdict pin` workflow, which republishes the chosen
    archive as a release asset, refreshes drifted fingerprints with
    `rake fingerprints:refresh`, and opens a PR — a JMdict change arrives as one
    reviewable commit instead of reddening an unrelated PR.
  - Validation recognises the archive on disk plus the accumulated history in
    `KNOWN_JMDICT_SHA256S` (`scripts/validate_entry.rb`), since entries keep the
    generation they were reconciled against. Never drop a hash from that list
    while any entry still carries it.

  Refreshing a fingerprint only asserts that the sense's identity has moved. It
  does not update the derived sections, so check parts of speech, glosses and
  language sources against JMdict for any entry the refresh reports.

Optional file keywords:

```org
#+CREATED_AT: 2026-07-17
#+UPDATED_AT: 2026-07-17
#+DEFAULT_AUTHOR_ID: antigravity
#+DEFAULT_LICENSE: CC-BY-SA-4.0
#+DEFAULT_SOURCE_TYPE: original
#+DEFAULT_STATUS: draft
```

Dates use ISO 8601. Generated exporters may replace `UPDATED_AT`; translators
must not use it as a review record.

`DEFAULT_AUTHOR_ID` names who wrote the text: `author_cycle.rb` writes the
provider it ran (`antigravity`, `claude`, `codex`).

`DEFAULT_AUTHOR_ID`, `DEFAULT_LICENSE`, `DEFAULT_SOURCE_TYPE`, and
`DEFAULT_STATUS` set the file-wide provenance values that authored blocks
(`uk-`, `note-`, `ex-`, and other learner enrichments) inherit when their own
provenance drawer omits that property. `CREATED_AT` on an authored block
defaults to the file's `#+CREATED_AT` in the same way. See §9 for how a block
overrides a default.

## 6. Required top-level order

Top-level headings occur at most once and in this order:

```org
* Forms
* Sense s-<ent_seq>-<three digits>
* Pronunciation
* Media
* Entry notes
```

There must be one `Forms` heading and at least one `Sense` heading.
`Pronunciation`, `Media`, and `Entry notes` are optional.

## 7. Forms

### 7.1 Written forms

Each JMdict `k_ele` becomes one heading:

```org
** Written form wf-1464530-001
:PROPERTIES:
:TEXT: 日本語
:END:
*** Information
*** Priorities
- news1
- nf02
```

- `TEXT` preserves `keb` exactly after NFC normalization.
- `Information` contains one raw JMdict `ke_inf` code per item.
- `Priorities` contains one raw `ke_pri` code per item.
- Empty `Information` and `Priorities` headings are allowed.
- A kana-only entry has no `Written form` headings.

### 7.2 Readings

Each JMdict `r_ele` becomes one heading:

```org
** Reading rd-1464530-001
:PROPERTIES:
:TEXT: にほんご
:NO_KANJI: false
:END:
*** Applies to written forms
- *
*** Information
*** Priorities
- news1
- nf02
```

- `TEXT` preserves `reb`.
- `NO_KANJI` is `true` exactly when JMdict has `re_nokanji`.
- `Applies to written forms` contains `*` when there are no `re_restr`
  elements; otherwise it contains referenced written-form IDs, one per item.
- `Information` preserves raw `re_inf` codes.
- `Priorities` preserves raw `re_pri` codes.
- Every entry has at least one reading.

IDs are assigned in JMdict source order and never reused inside an entry.

## 8. Senses

Each semantic sense is represented by a stable local sense heading:

```org
* Sense s-1464530-001
:PROPERTIES:
:SOURCE_SENSE_INDEX: 1
:SOURCE_FINGERPRINT: <sha256>
:LEARNER_PRIORITY: primary
:END:
```

JMdict does not provide permanent sense IDs. The local ID remains stable during
reconciliation. `SOURCE_SENSE_INDEX` records the current source position, while
`SOURCE_FINGERPRINT` detects edits or reordering. `LEARNER_PRIORITY` is
optional; when present its only value is `primary`, marking the sense(s) a
learner is most likely to need for a common word (see §10 for the example
requirement this triggers). Absence means "not marked," not "not primary."

`SUPERSEDED_BY` is optional and marks an outdated name: a country, city,
occupation or illness that Japanese now officially or normally calls something
else. Its value is the current name as usually written (`:SUPERSEDED_BY: キーウ`
on キエフ, `看護師` on 看護婦). Leave it off a name whose referent is gone (ソ連) and
off words that are merely old; JMdict's `dated`, `hist` and `arch` tags cover
those.

Required sense subsections, in order:

```org
** Applies to forms
** JMdict metadata
** English glosses
** Ukrainian glosses
```

Optional sense subsections, when present, follow in this order:

```org
** Russian reference
** Learner notes
** Collocations
** Constructions and derivatives
** Related words
** Idioms and proverbs
** Examples
```

`Applies to forms`, `English glosses`, and `Ukrainian glosses` remain present
even when empty, because their absence would be ambiguous with "not yet
authored." `JMdict metadata` remains present as a heading, but its own child
subsections follow the omit-when-empty rule in §8.2. All other subsections —
required or optional — are omitted entirely when they contain no items,
per §15. Fixed ordering still provides predictable folding and prevents an
enrichment from being placed under the wrong sense when present. An absent
subsection means "not recorded," never "verified absent."

### 8.1 Sense restrictions

```org
** Applies to forms
*** Written forms
- *
*** Readings
- *
```

Use `*` when unrestricted. Otherwise list stable `wf-...` or `rd-...` IDs.
These preserve JMdict `stagk` and `stagr` without copying fragile display text.
`Applies to forms` is omitted entirely only when *both* `Written forms` and
`Readings` would be the wildcard `- *`; if either list is restricted, the
whole section is written out in full, including the unrestricted list.

### 8.2 JMdict metadata

```org
** JMdict metadata
*** Parts of speech
- n
```

`Parts of speech` is the only child subsection that is effectively always
present for a real sense. `Fields`, `Miscellaneous and register`, `Dialects`,
`Sense information`, `Cross-references`, `Antonyms`, and `Language sources`
are each omitted whenever they have no items.

Raw JMdict codes are canonical. Human-readable Ukrainian labels are generated
from a versioned tag catalogue and are not written into every entry.

`Cross-references` and `Antonyms` initially preserve the original JMdict text.
When resolved, use:

```org
- target :: 1234560#s-1234560-002
- source-text :: 書く・かく・2
```

One reference is one child heading if it needs both fields. Never discard the
source text after resolution.

A language source is a child heading because it has attributes:

```org
*** Language source ls-s-1234560-001-001
:PROPERTIES:
:LANG: eng
:TYPE: full
:WASEI: false
:END:
- text :: computer
```

The text may be empty. `LANG` defaults to `eng`, `TYPE` to `full`, and `WASEI`
to `false`, but the normalized Org form writes all three explicitly.

### 8.3 English glosses

An English gloss with default attributes (`LANG: eng`, `TYPE: plain`,
`GENDER: none`) is a plain list item, not a heading:

```org
** English glosses
- Japanese (language)
```

A gloss is only expanded to its own heading with a full drawer when it has a
non-default `TYPE`, `GENDER`, or `LANG`:

```org
*** en-s-1464530-001-002
:PROPERTIES:
:LANG: eng
:TYPE: fig
:GENDER: none
:PRIMARY: false
:END:
- text :: figurative sense
```

`TYPE` is `plain` when `g_type` is absent; otherwise preserve the JMdict value
such as `lit`, `fig`, or `expl`. `GENDER` and `PRIMARY` preserve `g_gend` and
nested `pri` information. The stable `en-...` local ID is not assigned to
compact plain-list glosses: nothing references it, JMdict source order is
preserved by list order, and `SOURCE_FINGERPRINT` covers the sense's complete
gloss set, so no reconciliation signal is lost by dropping it. A gloss that
gains a non-default attribute during reconciliation is promoted to a heading
and assigned the next unused `en-` ID for that sense.

### 8.4 Ukrainian glosses

Each Ukrainian equivalent is a reviewed unit rather than an anonymous bullet:

```org
*** uk-s-1464530-001-001
:PROPERTIES:
:STATUS: draft
:TRANSLATOR_ID: codex
:TRANSLATED_AT: 2026-07-17
:REVIEWER_ID:
:REVIEWED_AT:
:SOURCE_TYPE: original
:LICENSE: CC-BY-SA-4.0
:END:
- text :: японська мова
- qualifier :: neutral
```

Rules:

- `STATUS` is `untranslated`, `draft`, or `reviewed`.
- `TRANSLATOR_ID` and `REVIEWER_ID` refer to a future contributor registry.
- A person must not review their own translation for a `reviewed` state.
- `text` is a concise Ukrainian equivalent, not an English sentence translated
  word-for-word.
- `qualifier` is optional and may record register, domain, grammatical case
  behavior, or a short disambiguator.
- Several Ukrainian glosses are separate headings, not synonyms separated by
  commas.
- Ukrainian typography follows current Ukrainian orthography; dictionary
  glosses begin lowercase unless inherently capitalized.

### 8.5 Russian reference

Russian JMdict glosses may be retained for translators but are never a source
to be mechanically translated. Each reference is a plain list item recording
its original JMdict sense index and text:

```org
** Russian reference
- 5 :: японский язык
```

The `ru-ref-` heading form with its own `SOURCE_SENSE_INDEX` drawer is used
only when a reference needs additional properties beyond the index; the
compact `<source_sense_index> :: <text>` form is otherwise preferred.
Applications may hide this section from ordinary learners.

## 9. Learner enrichments

Every enrichment child heading has a stable ID and a provenance drawer. The
full drawer form is:

```org
:PROPERTIES:
:SOURCE_TYPE: original
:AUTHOR_ID: codex
:LICENSE: CC-BY-SA-4.0
:CREATED_AT: 2026-07-17
:STATUS: draft
:END:
```

When the file declares `#+DEFAULT_AUTHOR_ID`, `#+DEFAULT_LICENSE`,
`#+DEFAULT_SOURCE_TYPE`, and/or `#+DEFAULT_STATUS` (§5), a block's drawer
omits any of `AUTHOR_ID`, `LICENSE`, `SOURCE_TYPE`, and `STATUS` whose value
equals that default; `CREATED_AT` is likewise omitted when it equals the
file's `#+CREATED_AT`. A property present in the block always overrides the
file default — this is how one entry can mix ordinary authored content with,
for example, a single `licensed-corpus` example. A drawer that would become
empty after omitting defaulted properties is still written as `:PROPERTIES:`
/ `:END:` with no lines between, never omitted outright, so the heading's
stable ID and drawer position stay predictable. Properties with real
per-block meaning — `LEVEL`, `REGISTER`, `SOURCE_ID`, `SOURCE_URL` — are kept
whenever they are non-empty regardless of any file default.

A reviewed enrichment may also carry `REVIEWER_ID` and `REVIEWED_AT`, with the
same meaning they have on Ukrainian glosses (§8.4): an independent reviewer and
the review date. Web contributions record them (see `docs/web-contributions.md`).

Allowed `SOURCE_TYPE` values are `original`, `licensed-corpus`, `public-domain`,
and `external-reference`. An `external-reference` may link to information but
must not reproduce protected text.

### 9.1 Learner notes

Use separate items for distinct pedagogical facts:

```org
*** note-s-1464530-001-001
<provenance drawer>
- UK :: У конструкції 日本語で частка で позначає мову спілкування.
- LEVEL :: beginner
- REGISTER :: neutral
```

`LEVEL` is `beginner`, `intermediate`, or `advanced`. It is editorial guidance,
not a JLPT claim.

### 9.2 Collocations

```org
*** col-s-1464530-001-001
<provenance drawer>
- JA :: 日本語を話す
- READING :: にほんごをはなす
- UK :: говорити японською
- PATTERN :: 日本語を + verb
- REGISTER :: neutral
```

Collocations are conventional combinations, not full example sentences.

### 9.3 Constructions and derivatives

Use this section for productive patterns and derived lexemes. Record the exact
relationship:

```org
- RELATION :: derivative
- TARGET :: 日本語学
```

When a target has a JMdict entry, also record `TARGET_ID`.

### 9.4 Related words

Use typed relationships such as `synonym`, `near-synonym`, `contrast`,
`transitive-pair`, `intransitive-pair`, `formal-alternative`, or
`colloquial-alternative`. A learner note should explain important differences;
do not present near-synonyms as interchangeable.

### 9.5 Idioms and proverbs

Idioms use the same provenance requirements as examples. Provide literal and
idiomatic Ukrainian explanations separately when useful.

## 10. Examples

Each example belongs to one sense:

```org
*** ex-1464530-001-001
:PROPERTIES:
:SOURCE_TYPE: original
:SOURCE_ID:
:SOURCE_URL:
:AUTHOR_ID: codex
:LICENSE: CC-BY-SA-4.0
:CREATED_AT: 2026-07-17
:STATUS: draft
:LEVEL: beginner
:REGISTER: neutral
:END:
- JA :: 日本語を勉強しています。
- READING :: にほんごをべんきょうしています。
- ROMAJI :: Nihongo o benkyou shite imasu.
- UK :: Я вивчаю японську мову.
- EN :: I am studying Japanese.
- FOCUS :: 日本語
```

Rules:

- `JA`, `READING`, and `UK` are required.
- `EN`, `ROMAJI`, and `FOCUS` are optional but recommended for beginner-facing
  entries.
- `READING` must preserve word boundaries only if a future tokenizer specifies
  them; version 1 stores continuous kana.
- `ROMAJI` is sentence-initially capitalized Modified Hepburn for display.
- `FOCUS` gives the exact surface form demonstrated in the sentence.
- A sense marked `:LEARNER_PRIORITY: primary` (§8) requires at least three
  examples with a graded mix of `LEVEL` values — at minimum one `beginner`,
  one `neutral`- or `intermediate`-register example, and one further
  `intermediate` example — so a learner sees a minimal case, a typical case,
  and a context-rich case. This is a structural validation requirement (§18),
  not just editorial guidance. A `core` entry (§19.1) needs only one example on
  that sense, and a short entry (§19.1) marks no such sense. Examples on a
  sense without `LEARNER_PRIORITY` remain optional at every quality profile.
- Corpus examples require the corpus sentence ID, URL when available, exact
  licence, and attribution. Audio licensing is tracked separately.
- Do not assume a sentence licence also covers attached audio.

## 11. Pronunciation and pitch accent

JMdict readings do not encode pitch accent. Accent data is optional and must
have an independent source. The reading's kana is the spelling authority;
accent records describe how that reading is pronounced in a named system.

```org
* Pronunciation
** Accent accent-rd-1464530-001-001
:PROPERTIES:
:TARGET_ID: rd-1464530-001
:SYSTEM: Tokyo
:MORA_COUNT: 4
:DROP_AFTER: 0
:PATTERN: heiban
:MORA_PATTERN: LHHH
:CONTEXT: lexical
:SOURCE_ID: <source catalogue ID>
:SOURCE_VERSION: <release or commit>
:SOURCE_URL: <URL>
:LICENSE: <licence>
:STATUS: imported
:VERIFIED_AT: 2026-07-17
:END:
```

`DROP_AFTER: 0` means no lexical drop (heiban). Accent can vary by region,
speaker, compound context, and inflection, so multiple sourced patterns are
allowed. `CONTEXT` is `lexical`, `isolated`, `with-particle`, `compound`, or
`inflected`. A lexical noun record should be tested with a following particle
because that distinguishes heiban from odaka. `MORA_PATTERN` is a
learner-facing H/L summary, not a replacement for `DROP_AFTER`.

Allowed `STATUS` values are `imported`, `cross-checked`, `reviewed`, and
`conflict`; `unreviewed-analysis` is reserved for a provisional pattern
measured from audio. Never infer the canonical pattern from TTS output. Such a
provisional record must be checked against an accent source before promotion.

### Accent source policy

| Source | Project use | Licence / restriction |
|---|---|---|
| [Kanjium accents](https://github.com/mifunetoshiro/kanjium/blob/master/data/source_files/raw/accents.txt) | Default import source; pin a commit and join on written form plus reading | CC BY-SA 4.0; preserve attribution and ShareAlike notice |
| [NINJAL UniDic](https://clrd.ninjal.ac.jp/unidic/en/download_en.html) | Independent structured cross-check, including accent type and pronunciation fields | Contemporary Written/Spoken Japanese releases are GPL/LGPL/New BSD triple-licensed; record the exact edition and version |
| [OJAD](https://www.gavo.t.u-tokyo.ac.jp/ojad/eng/pages/home) | Manual learner/editor check for Tokyo accent, conjugation, and example audio | Education and academic research only; do not copy its database or audio into public releases |

`rake entries:import_accents` (`scripts/import_kanjium_accents.rb`) writes
these records from Kanjium at commit `8a0cdaa16d64a281a2048de2eee2ec5e3a440fa6`.
A row joins an entry reading on written form plus reading; a kana-only row
joins on the reading alone, and is skipped when homophones leave more than one
kana entry. An accent imported before such a homophone was added stays when the
reading is spelled exactly like the row and the entry is normally written in
kana; a word without written forms keeps it in both scripts (がりがり beside
ガリガリ). A `NO_KANJI` respelling (ヘン beside へん in 変) takes the accents of the
reading it respells. A drop list such as `2,0` becomes one record per distinct drop,
numbered `-001`, `-002`, … in source order; part-of-speech prefixes such as
`(名)` are dropped because the schema has no field for them. The importer owns
only Kanjium blocks still `STATUS: imported` whose sole item is `- reading ::`;
editing one (adding `explanation-uk`, promoting its status) hands it to people,
and re-runs then keep it and skip its drop.

Kanjium's README identifies `accents.txt` as pitch locations for 124,137
words and requests attribution for the pitch notation. UniDic represents an
accent type by the mora count before the drop, with `0` for heiban. OJAD is
especially useful when an inflected form or sentence prosody needs a human
check, but its usage restriction makes it reference-only here. If sources
disagree, retain each sourced record, mark them `conflict`, and do not silently
choose one.

## 12. Audio and other media

Jisho demonstrates the value of word audio and example search, but its audio
provider relationship does not grant this project redistribution rights. This
dictionary accepts audio only when the individual asset has a compatible,
recorded licence.

```org
* Media
** Audio audio-rd-1464530-001-001
:PROPERTIES:
:TARGET_TYPE: reading
:TARGET_ID: rd-1464530-001
:SOURCE_ID: <source catalogue ID>
:SOURCE_URL: <original asset URL>
:ASSET_PATH: assets/audio/<source>/<asset-id>.ogg
:MIME: audio/ogg
:LICENSE: <licence>
:SPEAKER_ID: <speaker or voice ID>
:SPEAKER_REGION: Tokyo
:RECORDING_TYPE: human
:ENGINE:
:ENGINE_VERSION:
:VOICE_MODEL:
:VOICE_VERSION:
:GENERATION_INPUT:
:RECORDED_AT:
:GENERATED_AT:
:DISTRIBUTION_TERMS_URL:
:CREDIT:
:VERIFIED_AT: 2026-07-17
:END:
- text :: 日本語
- reading :: にほんご
```

`TARGET_TYPE` is `reading`, `example`, or `note`. `RECORDING_TYPE` is `human`
or `tts`. Human recordings leave the TTS-only fields empty. TTS records must
pin the engine, voice/model, generation input and date, distribution terms,
and exact public credit. Audio `STATUS` is `draft`, `reviewed`, or `rejected`.
A URL alone is not permission to redistribute. `ASSET_PATH` is deliberately
named instead of Org's special `FILE` property so `org-lint` does not interpret
dictionary media metadata as deprecated Babel configuration.

### TTS choices and generation policy

| Renderer | Recommendation | Distribution requirements |
|---|---|---|
| [Open JTalk](https://open-jtalk.sourceforge.net/) | Reproducible offline baseline and CI renderer; intelligible but noticeably synthetic | Engine is Modified BSD; the bundled NIT ATR503 M001/Mei voices are CC BY 3.0, so ship attribution and licence notice |
| [VOICEVOX Nemo](https://voicevox.hiroshiba.jp/nemo/) | Preferred optional high-quality learner audio after editorial review | Generated audio may be used commercially or non-commercially with credit; current terms prohibit machine-learning use |

Regular character voices in VOICEVOX can have additional character-specific
terms, so the generic Nemo edition is easier to audit. The VOICEVOX API exposes
an editable `AudioQuery`: generation tooling should inspect and, when needed,
correct its accent phrases before synthesis. Store the query alongside build
metadata when VOICEVOX is used.

For a word recording:

1. Resolve one exact JMdict reading; never send ambiguous kanji alone.
2. Resolve the accent nucleus from an approved accent source.
3. Synthesize the kana reading at a learner-friendly speed. For nouns, also
   generate a private QA take with `が` so editors can hear heiban versus
   odaka; the public asset may remain the isolated word.
4. Check mora segmentation, devoicing, long vowels, gemination, and the accent
   drop. TTS is allowed to realize the record, not to decide it.
5. Normalize loudness, encode the public Ogg/Opus asset, and record SHA-256,
   duration, engine, model, input, generation date, licence, and credit in the
   asset manifest.
6. Mark audio `reviewed` only after a human has listened to it. Until then it
   remains a clearly labelled TTS draft.

Allowed canonical audio formats are Ogg Vorbis/Opus and MP3. Exporters may
transcode only when the source licence permits derivatives. Checksums belong in
an asset manifest rather than every entry.

Stroke-order diagrams, kanji metadata, and images follow the same source and
licence rules. Prefer joining KANJIDIC2 and KanjiVG during export instead of
duplicating their data inside every vocabulary entry.

## 13. Source fingerprints

`SOURCE_FINGERPRINT` is SHA-256 over UTF-8 bytes of compact canonical JSON.
The JSON object uses this exact key order:

```text
ent_seq, sense_index, stagk, stagr, pos, xref, ant, field, misc,
s_inf, lsource, dial, gloss, example
```

Rules:

- Strings are NFC.
- Arrays preserve JMdict source order.
- Missing repeatable elements are empty arrays.
- `lsource` objects use key order `lang`, `type`, `wasei`, `text` and write
  explicit defaults.
- `gloss` objects use key order `lang`, `type`, `gender`, `primary`, `text` and
  write explicit defaults.
- `example` objects preserve source identifiers, focus text, and sentences with
  explicit language codes.
- JSON uses no insignificant whitespace and ends without a newline.
- Entity names such as `n` are hashed as stable JMdict codes, not expanded
  English descriptions.

Changing only Ukrainian authored content does not change the source
fingerprint. Any imported source change forces reconciliation before the sense
may remain `reviewed`.

## 14. Unknown future JMdict data

An importer must never silently discard an element or attribute it does not
understand. It must:

1. preserve the entry's original XML fragment in an import cache;
2. write the unknown name and value under `JMdict metadata / Unknown source
   data`;
3. emit a validation warning containing the file, sense, and source name;
4. block `reviewed` status until the schema mapping is decided.

Unknown raw data is not exported as if it were a understood public field.

## 15. Comments and empty sections

- Comments may explain editorial decisions but are not application data.
- A parser ignores lines beginning with `# `.
- Comments must not be used to store translations, source IDs, or licences.
- Omit-when-empty is the default for list subsections: `Information`,
  `Priorities`, `Fields`, `Miscellaneous and register`, `Dialects`, `Sense
  information`, `Cross-references`, `Antonyms`, `Language sources`, and every
  optional sense subsection in §8 (`Russian reference`, `Learner notes`,
  `Collocations`, `Constructions and derivatives`, `Related words`, `Idioms
  and proverbs`, `Examples`) are omitted entirely when they have no items.
  Absence means "none recorded yet," exactly as an empty section meant in
  schema version 1 — only the surface representation changed.
- `Applies to forms`, `JMdict metadata`, `English glosses`, and `Ukrainian
  glosses` remain present even when structurally empty, because a learner or
  reconciliation tool must be able to tell "this sense has zero Ukrainian
  glosses yet" from "this sense heading doesn't exist." `Applies to forms` is
  the one exception within that group: it is omitted when both `Written
  forms` and `Readings` are the unrestricted wildcard `- *` (§8.1), since that
  is the overwhelmingly common case and carries no information.
- Optional top-level `Pronunciation`, `Media`, and `Entry notes` headings may be
  omitted when they contain no data.
- `STATUS: untranslated` is explicit workflow data and is not represented by an
  empty Ukrainian section alone.

## 16. Editable and generated fields

Authored in Org:

- Ukrainian glosses and explanations;
- learner notes, collocations, constructions, relationships, and examples;
- contributor and review metadata;
- licensed pronunciation and media references.

Imported but not casually edited:

- IDs, forms, readings, restrictions, JMdict metadata, English glosses,
  Russian reference, source indexes, and fingerprints.
- Compact English-gloss and Russian-reference list items (§8.3, §8.5) are
  imported data written in a terser surface syntax; they are exactly as
  immutable by hand as the heading form they replace.

Generated elsewhere:

- romaji validation aliases;
- resolved cross-reference IDs;
- inherited JMdict POS/display labels;
- frequency ranks from external corpora;
- JLPT and kanji details;
- JSON, SQLite, search indexes, and app-specific records.

Manual edits to imported fields must be rejected unless performed through an
explicit reconciliation command that records the reason.

## 17. Ordering and stable IDs

- Preserve JMdict source order for forms, readings, senses, tags, and glosses.
- Preserve authored order for Ukrainian glosses and learner enrichments.
- Numeric suffixes are three digits and never renumbered merely to close gaps.
- Deleted local IDs are not reused.
- Moving an item does not change its ID.
- A source item that changes substantially keeps its local ID only after
  explicit reconciliation.

ID prefixes:

| Prefix | Meaning |
|---|---|
| `wf-` | written form |
| `rd-` | reading |
| `s-` | sense |
| `en-` | English gloss |
| `uk-` | Ukrainian gloss |
| `ru-ref-` | Russian source reference |
| `note-` | learner note |
| `col-` | collocation |
| `con-` | construction or derivative |
| `rel-` | related-word relation |
| `idiom-` | idiom or proverb |
| `ex-` | example |
| `accent-` | pitch-accent record |
| `audio-` | audio record |

## 18. Validation requirements

A strict validator must reject:

- invalid UTF-8 or non-NFC text;
- CRLF, tabs, trailing whitespace, and malformed headings;
- a path that disagrees with `JMDICT_ID` or `ROMAJI`;
- a missing or unknown `QUALITY_PROFILE`;
- unknown or duplicated required headings/properties;
- duplicate stable IDs;
- missing readings or senses;
- invalid restrictions or references to nonexistent local IDs;
- unknown workflow states;
- a reviewed gloss without translator, independent reviewer, and dates;
- an enrichment without author, source type, and licence;
- media without source and licence;
- a stale source fingerprint;
- unknown JMdict data that was discarded;
- malformed locale codes, dates, hashes, MIME types, or asset paths;
- `QUALITY_PROFILE: gold` when the entry or any Ukrainian gloss is not
  `reviewed`;
- a list subsection covered by the omit-when-empty rule (§15) that is present
  but has no items — it must be omitted, not written empty;
- a provenance property present in a block with the exact same value as the
  file's matching `#+DEFAULT_*` keyword — it must be omitted from the block
  and inherited instead;
- Cyrillic text in Japanese fields (`JA`, `READING`, or `FOCUS`);
- a Cyrillic letter touching kana or kanji on any line (`舌なмずり`, `про投球`):
  a mistyped letter or a missing space;
- kanji in `- READING ::` fields (which must be kana-only furigana);
- a space in a `READING` whose `JA` sentence has none;
- a `SUPERSEDED_BY` value that is not one Japanese name or is a form of the
  entry itself;
- an example without `JA`, `READING` or `UK`;
- a learner note or example outside its own section (§8);
- an empty `- text ::` list item in a Ukrainian gloss block;
- a `ROMAJI` header that does not match the computed transliteration of `PRIMARY_READING`;
- an unrecognised `JMDICT_SOURCE_SHA256` archive hash;
- a sense with `:LEARNER_PRIORITY: primary` that has fewer than three
  examples, or whose examples do not include at least one `beginner` and one
  `intermediate` (or `neutral`-plus-`intermediate`) `LEVEL` (§10). This rule
  replaces the informal "three examples per common word" guidance with a
  structural gate; senses without `LEARNER_PRIORITY` are not held to it. In a
  `core` entry (§19.1) that sense needs only one example, of any `LEVEL`;
- a `core` entry with no primary sense that is not a narrow term (§19.1).

Validation should compare learner-content coverage with the declared profile.
It must not warn that Core lacks examples or that Learner lacks audio. Content
coverage quality and structural validity are different concerns.

## 19. Progressive quality profiles

The schema describes the richest entry the project can represent; it is not a
requirement to research every optional field before publishing a useful word.
`QUALITY_PROFILE` makes editorial depth explicit and supports gradual work.

All profiles preserve the complete imported JMdict layer: every form, reading,
sense, restriction, tag, source fingerprint, and English gloss. That layer is
mechanical source fidelity, not recurring translation work. The profiles govern
the Ukrainian learner layer.

### 19.1 Core

The minimum useful dictionary entry:

- a resolved JMdict ID, primary spelling, reading, and part of speech;
- the lossless JMdict structure required elsewhere in this document;
- at least one concise, independently authored Ukrainian draft gloss for every
  sense;
- explicit qualifiers where otherwise identical Ukrainian glosses would be
  misleading.

A **short entry** is a core entry with no `:LEARNER_PRIORITY: primary` sense and
so no example. Only a narrow term may be one: a word without a JMdict priority
tag whose every English sense has a field tag other than `food`, is rare or archaic, or is a name
(`lib/narrow_term.rb`). Any other core entry without a primary sense fails
validation.

Core does not require notes, collocations, pitch accent, or audio. A sense
marked `:LEARNER_PRIORITY: primary` needs one example of any `LEVEL`; other
senses need none. The word cycles write rare words (beyond the first 70,000
entries) as core entries with that single example.
For a highly polysemous word that cannot be translated responsibly in the
current task, leave it unclaimed rather than publishing guessed glosses.

### 19.2 Learner

Learner includes Core and adds practical help for senses marked
`:LEARNER_PRIORITY: primary` (§8):

- one short Ukrainian distinction or usage note where the gloss alone is not
  enough;
- essential government, case, conjugation, register, or politeness guidance
  when relevant;
- the graded example set §10 and §18 require on every `primary` sense.

Do not add a note merely to satisfy the profile when the word is already clear.

### 19.3 Enriched

Enriched includes Learner and adds the high-value material that is available
and relevant, such as:

- frequent collocations and constructions;
- links to confusing, contrasting, or closely related words;
- broader example coverage across important senses;
- sourced Tokyo pitch accent;
- compatibly licensed human audio or clearly labelled, reviewed TTS.

Pitch and audio are not mandatory when no compatible, trustworthy source is
available.

### 19.4 Gold

Gold is the highest editorial gate for especially important entries:

- every Ukrainian sense and qualifier has been independently reviewed;
- learner notes, grammar, register, and common collocations cover the material
  distinctions a Ukrainian learner is likely to need;
- examples are varied, natural, sourced, and reviewed;
- all provenance, licences, cross-references, pronunciation records, and media
  present in the entry have been checked.

`QUALITY_PROFILE` measures breadth; `ENTRY_STATUS` measures review confidence.
They are independent through Enriched: an entry may be Enriched and draft, or
Core and carefully reviewed. Gold is the exception and requires reviewed entry
and gloss states. Profiles only move upward during ordinary enrichment.
Validation warnings must be calibrated to the declared profile rather than
treating every absent optional section as unfinished work.

“Complete” never means filling fields with guesses. A visible, tracked gap is
better than unsourced data.

## 20. External source architecture

Follow the modular pattern used by mature learner dictionaries:

- JMdict: vocabulary identity and semantics;
- JMnedict: names, kept separate from ordinary vocabulary;
- KANJIDIC2: kanji readings and metadata;
- KanjiVG: stroke order, subject to its licence;
- Tatoeba or another corpus: examples, only with sentence-level attribution and
  compatible licences;
- Kanjium plus a pinned commit: importable Tokyo pitch accent;
- UniDic: an independently licensed pronunciation/accent cross-check;
- OJAD: reference-only accent and prosody review, never redistributed;
- approved human recordings, Open JTalk, or VOICEVOX Nemo: audio, with
  asset-level terms and attribution;
- BCCWJ frequency tables: translation prioritization and frequency context,
  used according to their research/education and redistribution terms;
- independently authored Ukrainian editorial content: the public learner layer.

Jisho is a useful product reference, not a source to scrape. Its About page
attributes vocabulary to JMdict, kanji data to KANJIDIC2/Radkfile, names to
JMnedict, examples to Tatoeba, and audio to WaniKani. This project records those
concerns independently so one provider's licence never leaks into another
field.
