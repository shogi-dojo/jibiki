# Subject glossaries

`glossaries/` holds the terms of one subject, kept beside the entries rather
than as entries. There are three, the Japan Dojo glossaries of the club's games:

| File | Terms | JMdict field |
|---|---|---|
| `glossaries/shogi.json` | 1,080 shogi terms | `shogi` |
| `glossaries/go.json` | 430 go terms | `go` |
| `glossaries/mahjong.json` | 489 riichi mahjong terms | `mahj` |

## Why not entries

An entry is one JMdict entry. Of the shogi terms, about half have no JMdict
entry at all (most castles, tactics, slang and judgement phrases), and most of
the rest are everyday words (切れる, 大変, 交換) whose shogi meaning is no JMdict
sense, so there is no sense to hang a Ukrainian gloss on. A glossary term
therefore carries its own Ukrainian and English text, and only *points* at the
entry, and at the shogi senses, it belongs to when JMdict has them. A shogi
word never becomes a second entry.

## The file

```json
{"ja":"穴熊","kana":"あなぐま","romaji":"anaguma","category":"castles",
 "uk":"Анаґума…","note":"…","en":"Anaguma…",
 "jmdict_id":1254550,"senses":["s-1254550-003"]}
```

| Field | |
|---|---|
| `ja` | the headword, unique in the glossary; the term's address on the site (`/shogi/穴熊`, `/go/定石`, `/mahjong/立直`) |
| `kana`, `romaji` | reading, and its romaji as the club writes it |
| `category` | shogi: `pieces rules moves openings castles tactics endgame problems judgement game world variants slang`; go: `board rules moves shapes opening joseki tactics lifedeath endgame judgement game world slang`; mahjong: `tiles yaku scoring calls rules strategy table tournaments variants slang` |
| `uk`, `note` | Ukrainian meaning and an optional longer note |
| `en` | English meaning, shown as secondary text |
| `jmdict_id` | the JMdict entry with this spelling and reading, when there is exactly one (or exactly one with a sense in the subject) |
| `senses` | that entry's senses with the subject's JMdict field that apply to this spelling and reading |

Links are resolved against JMdict, not against `entries/`: a term may point at
an entry the dictionary has not authored yet. The site shows the link once the
entry exists.

## Where it is edited

Each glossary is generated from the copy that is edited:

- shogi: the main site's `japan_dojo_games/apps/main/src/content/shogi/vocabulary.json`;
- go: Igo Dojo's `dojo-platform/apps/igo/web/src/glossary/terms.json`;
- mahjong: Riichi Dojo's `dojo-platform/apps/riichi/web/src/glossary/terms.json`.

```sh
rake "glossaries:import[../japan_dojo_games/apps/main/src/content/shogi/vocabulary.json]"
ruby scripts/import_glossary.rb --domain go ../dojo-platform/apps/igo/web/src/glossary/terms.json
ruby scripts/import_glossary.rb --domain mahjong ../dojo-platform/apps/riichi/web/src/glossary/terms.json
rake glossaries:check
```

Only the words are copied: the board positions stay in the apps.

The import resolves the links in one pass over the JMdict archive (a few
seconds) and writes one term per line. `glossaries:check` (part of `rake`)
checks the shape, the Ukrainian against the house transliteration (yanagi
tier 1, when `rake translit:lexicon` has built the lexicon), and every link
against JMdict. CI runs `rake test`, which checks the shape of the committed
glossaries.

## On the site

The jibiki backend's content builder reads every glossary into its
`glossary_terms` table: matching terms are shown above word results, `#shogi`,
`#go` or `#mahjong` lists one glossary, a word page shows the subject meaning of
a linked entry, and each term has a page at `/<domain>/<ja>`.
