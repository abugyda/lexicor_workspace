## 0.3.0

### Breaking changes
- **`lexicor` no longer contains data.** The databases moved into four edition
  packages; add `lexicor` plus exactly one of them:

  | Package | Size | Adds |
  |---|---|---|
  | `lexicor_lite` | 2.9 MB | parts of speech, lemmatization |
  | `lexicor_essential` | 19.5 MB | concepts, domains, synonyms, `lookup()` |
  | `lexicor_standard` | 37.7 MB | relations, definitions, usage examples |
  | `lexicor_complete` | 56.0 MB | pronunciations, capitalisation, sense keys and frequencies, ILI/Wikidata links, verb frames, usage notes |

  Apps now download and bundle only the edition they use (0.2.0 shipped both
  databases, ~65 MB, to everyone).
- **`withDefinitions` is replaced by `edition`.** `Lexicor.init()` and
  `Lexicor.openSync()` take `edition: DictionaryEdition.…`; without it they open the
  richest installed edition. The old light database (relations, no definitions)
  has no exact replacement: use `lexicor_standard`.
- The data is rebuilt from **Open English WordNet plus 2026** (schema 3.0.1)
  instead of OEWN 2025: 40 new terms such as "large language model", "chat bot"
  and "access token", and small curation changes. Sense order changed for a few
  words (`lookup('einstein').primary` is now the "genius" sense).
- **`DomainCategory.pos` is renamed to `DomainCategory.part`**, matching
  `Concept.part`.

### New features
- **`Lexicor.partsOfSpeech(word)`** returns every part of speech a word can be,
  morphology included, in every edition.
- **`DomainCategory.forPart(part)`** lists the categories a concept of that part
  of speech can have (26 noun, 15 verb, 3 adjective, 1 adverb). Adjective
  satellites get the adjective categories, as WordNet files them.
- **`Lexicor.openSync({edition, customPath})`** opens a database synchronously
  from disk, for callers that can't `await` (such as Dart analyzer rules).
- **`edition`, `dataSource`, `hasConcepts`, `hasRelations`, `hasDefinitions`,
  `hasExamples`** describe the opened database. Features are detected from the
  file itself, so `customPath` works with any edition.
- Features an edition lacks return empty results (`related()`, `traverse()`,
  `examples()`, `definition`); `lookup()` on lite throws an `UnsupportedError`
  that names the package to add.
- Databases record their edition, OEWN source and schema version; Lexicor
  refuses a database built for a different schema version.
- **Works in AOT-compiled tools and analyzer plugins.** `sqlite3` 2.x is now
  allowed (`>=2.9.4 <4.0.0`). Version 2.x has no build hooks, which AOT plugin
  builds don't support, and loads the system SQLite library (`winsqlite3.dll` on
  Windows). Apps that use `sqlite3` 3.x keep working unchanged.
- Edition databases are found without `customPath` under AOT too: when
  `Isolate.resolvePackageUri` returns `null`, Lexicor reads the nearest
  `.dart_tool/package_config.json` above the running script or working
  directory.

### Fixes
- **No more lost usage examples.** Upstream example ids aren't unique, and 0.2.0
  silently dropped ~7% of examples (49,724 of 53,705). All 54,071 are now kept.
- **Regular inflections now resolve.** Morphology previously used only the
  WordNet irregular-form exception lists (~4.4k forms), so `lookup('users')`,
  `lookup('fetches')` and `lemmatize('repositories', SpeechPart.noun)` found
  nothing. Lookup and `lemmatize()` now apply WordNet's Morphy suffix rules for
  nouns, verbs and adjectives (including satellites), keeping only candidates that
  exist for that part of speech.
- `lemmatize()` no longer strips words that are already lemmas of the requested
  part of speech (`'seed'` stays `'seed'`, not `'see'`).
- Lookups are now case-insensitive without `COLLATE NOCASE`, which had disabled
  the `word.text` index and forced a full table scan on every uncached lookup
  (~5 ms → ~0.1–0.2 ms).
- The irregular-form exception lists are loaded into memory once at startup
  instead of being scanned on every lookup.

### Behaviour changes
- `LookupResult.resolvedForms` now starts with the lowercased query
  (`lookup('Bank').resolvedForms.first == 'bank'`). `LookupResult.query` still
  holds the original text.

## 0.2.0

### Breaking changes
- `Lexicor.morphology()` renamed to `Lexicor.lemmatize()`. The old name was
  misleading — the method returns the base lemma of an inflected form.

### New features
- **`withDefinitions` mode** — `Lexicor.init(withDefinitions: true)` loads
  `dictionary_full.sqlite` and populates `Concept.definition` on every lookup
  result. Defaults to `false` for backward-compatible lightweight operation.
- **`Concept.definition`** — new nullable getter on the `Concept` interface.
  Returns the WordNet synset gloss when `withDefinitions: true`, otherwise `null`.
- **`Lexicor.synonyms(concept)`** — returns all words that share the same synset
  (strict synonyms within the exact same sense).
- **`Lexicor.traverse(concept, type, {maxDepth})`** — recursively walks a
  relation hierarchy (e.g. hypernym chain) using a single SQLite recursive CTE.
  Returns `List<RelatedWord>` where each entry carries a `depth` field. Throws
  `ArgumentError` for non-recursive relation types.
- **`Lexicor.examples(concept)`** — returns usage example sentences from the
  `sample` table in the full database. Returns an empty list in light mode.
- **`Lexicor.lookupBatch(words)`** — looks up a list of words, returning a
  `Map<String, LookupResult>`. Repeated words are served from the lookup cache.
- **`RelatedWord.depth`** — new field (default `1`). Always `1` for `related()`;
  reflects traversal depth for `traverse()`.

### Performance improvements
- `Lexicor.related(concept, type: ...)` now filters in SQL via a dedicated
  prepared statement, avoiding unnecessary row fetches.
- `lookup()` results are LRU-cached (default 512 entries).
- Both caches share the same LRU eviction helper.

### Fixes
- `Lexicor.init()` now opens assets in `OpenMode.readOnly`.
- `path` moved from `dependencies` to `dev_dependencies`.
- README corrected (`semantic`/`lexical`, `byType`, version badge).

### Build tooling
- `tool/sql/migration_full.sql` — full schema with `definition` + `sample` table.
- `tool/sql/oewn.sql` — source schema reference.
- `build_database.dart` — supports `--full`, no flag, `--all`.
- Three melos scripts: `build`, `build:full`, `build:all`.

### Tests
- Integration tests use `markTestSkipped` when assets are absent.
- New unit tests: `lookupBatch`, `synonyms`, `traverse`, `examples`,
  `definitions`, lookup caching, invalid-concept guard.
- `test_db.dart` extended with synonym, traverse, and sample data.

---

## 0.1.4

- **Performance**: All SQL queries are `PreparedStatement` instances.
- **Example**: `lexicor_demo.dart` expanded.

## 0.1.3

- **Documentation**: Fixed typo in README.

## 0.1.2

- **Refactor**: Consolidated `ConceptImpl` into `concept.dart`.
- **Feature**: Added `example/check_db_size.dart`.

## 0.1.1

- **Examples**: Added `lexicor_demo.dart` and `benchmark.dart`.

## 0.1.0

- 🚀 Initial release.