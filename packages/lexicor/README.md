# Lexicor

[![pub package](https://img.shields.io/pub/v/lexicor.svg)](https://pub.dev/packages/lexicor)

**Lexicor** is a strictly typed, highly optimized, offline interface for the
[Open English WordNet](https://en-word.net/).

Powered by an embedded SQLite database — no external APIs, no raw text parsing.

## ✨ Features

- **📦 Pick your data:** `lexicor` is code only. Add one edition package, from a 2.9 MB word-class
  list to the complete 56 MB WordNet, and ship only what you use.
- **🚀 Fast:** Sub-millisecond uncached lookups on disk (~0.1–0.2 ms including morphology), and
  repeated lookups served from cache.
- **🔒 Strictly Typed:** `Concept`, `SpeechPart`, `RelationType`, `DomainCategory`,
  `DictionaryEdition` — no magic strings or integers anywhere.
- **🧠 Morphology Aware:** WordNet-style lemmatization — regular inflections (*"users"* →
  *"user"*, *"fetches"* → *"fetch"*, *"happiest"* → *"happy"*) and irregular forms (*"ran"* →
  *"run"*, *"better"* → *"good"*).
- **🔗 Rich Relations:** Semantic (Concept-to-Concept) and Lexical (Word-to-Word) relations,
  filterable by type in SQL, plus recursive traversal in one query.
- **⚡ Flexible opening:** on disk (instant startup), in memory (fastest queries), or
  synchronously (for code that can't `await`, such as analyzer rules).

## 📚 Editions

`lexicor` contains no data. Add it together with **one** edition package; each edition includes
everything in the one above it.

| Edition   | Package             | Size    | Adds                                                                                                     |
|-----------|---------------------|---------|----------------------------------------------------------------------------------------------------------|
| lite      | `lexicor_lite`      | 2.9 MB  | parts of speech, lemmatization                                                                           |
| essential | `lexicor_essential` | 19.5 MB | concepts (synsets), domains, synonyms, `lookup()`                                                        |
| standard  | `lexicor_standard`  | 37.7 MB | relations, definitions, usage examples                                                                   |
| complete  | `lexicor_complete`  | 56.0 MB | pronunciations, capitalisation, sense keys and frequencies, ILI/Wikidata links, verb frames, usage notes |

All editions are built from Open English WordNet plus 2026 (schema 3.0.1).

| Method                                                        | lite | essential | standard | complete |
|---------------------------------------------------------------|:----:|:---------:|:--------:|:--------:|
| `partsOfSpeech()`, `lemmatize()`                              |  ✓   |     ✓     |    ✓     |    ✓     |
| `lookup()`, `lookupBatch()`, `synonyms()`                     |  —   |     ✓     |    ✓     |    ✓     |
| `related()`, `traverse()`, `Concept.definition`, `examples()` |  —   |     —     |    ✓     |    ✓     |

## 📦 Installation

```yaml
dependencies:
  lexicor: ^0.3.0
  lexicor_standard: ^0.3.0 # or lexicor_lite, lexicor_essential, lexicor_complete
```

## 🚀 Quick Start

```dart
import 'package:lexicor/lexicor.dart';

void main() async {
  final lexicor = await Lexicor.init(); // opens the edition package you added

  final result = lexicor.lookup('bank');
  print('Found ${result.concepts.length} concepts for "${result.query}"');

  for (final concept in result.concepts) {
    print('[${concept.part.label}] ${concept.category.label}');
    if (concept.definition != null) print('  ${concept.definition}');

    final hypernyms = lexicor.related(concept, type: RelationType.hypernym);
    for (final rel in hypernyms.items) {
      print('  -> is a type of: ${rel.word}');
    }
  }

  lexicor.close();
}
```

## 📖 Usage Guide

### Opening an edition

```dart
// The richest installed edition (complete > standard > essential > lite).
final lexicor = await Lexicor.init();

// A specific edition — its package must be in your dependencies.
final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);

// Memory mode — copy the database into RAM for the fastest repeated queries.
final lexicor = await Lexicor.init(mode: StorageMode.inMemory);

// Synchronous, from disk — for code that can't await (e.g. analyzer rules).
final lexicor = Lexicor.openSync(edition: DictionaryEdition.lite);

// What did we get?
lexicor.edition;      // DictionaryEdition.standard
lexicor.dataSource;   // 'oewn-plus-2026-sqlite-3.0.1'
lexicor.hasConcepts;  // false only in lite
lexicor.hasRelations; // standard and complete
```

If no edition package is installed, or the requested one is missing, `init()` throws a
`FileSystemException` that names the package to add.

### Word classes (every edition)

```dart
lexicor.partsOfSpeech('users');   // {SpeechPart.noun}  — via "user"
lexicor.partsOfSpeech('fetches'); // {SpeechPart.noun, SpeechPart.verb}
lexicor.partsOfSpeech('quickly'); // {SpeechPart.adverb}
lexicor.partsOfSpeech('xyzzy');   // {}
```

This is all the lite edition offers besides `lemmatize()`. Methods that need concepts, such as
`lookup()`, throw an `UnsupportedError` there.

### Morphology (every edition)

```dart
lexicor.lemmatize('ran', SpeechPart.verb);          // 'run'   (irregular)
lexicor.lemmatize('better', SpeechPart.adjective);  // 'good'  (irregular)
lexicor.lemmatize('repositories', SpeechPart.noun); // 'repository'
lexicor.lemmatize('baking', SpeechPart.verb);       // 'bake'
lexicor.lemmatize('seed', SpeechPart.verb);         // 'seed' — already a lemma

// Automatic during lookup (case-insensitive):
lexicor.lookup('Users').resolvedForms;   // ['users', 'user']
lexicor.lookup('loading').resolvedForms; // ['loading', 'load'] — noun + verb
```

Lemmatization follows WordNet's *Morphy* algorithm: irregular forms come from the WordNet
exception lists, and regular forms are found by stripping suffixes (`-s`, `-es`, `-ies`, `-ed`,
`-ing`, `-er`, `-est`, …) and keeping only candidates that exist in WordNet for that part of
speech. A word that is already a lemma of the requested part of speech is returned unchanged, so
*"seed"* is never stripped to *"see"*.

### Domain categories (essential and richer)

Every concept has a WordNet domain category, such as `noun.food` or `verb.motion`:

```dart
final concept = lexicor.lookup('apple').primary!;
concept.category;      // DomainCategory.nounFood
concept.category.part; // SpeechPart.noun

// All categories for a part of speech (satellites share the adjective ones):
DomainCategory.forPart(SpeechPart.verb); // [verbBody, verbChange, ...] (15)
```

### Synonyms (essential and richer)

```dart
final concept = lexicor.lookup('car').primary!;
lexicor.synonyms(concept); // ['car', 'auto', 'automobile', 'motorcar']
```

These are strict synonyms — words that share the exact same synset. For broader similarity, use
`related(concept, type: RelationType.similar)` (standard and richer).

### Batch lookup (essential and richer)

```dart
final results = lexicor.lookupBatch(['run', 'walk', 'swim', 'run']);
// 'run' is only queried once; the second entry is served from cache.
results['run']?.concepts.length;
```

### Definitions and examples (standard and richer)

```dart
final concept = lexicor.lookup('run').primary!;
concept.definition;        // "move fast by using one's feet..."
lexicor.examples(concept); // ['she ran to catch the bus', ...]
```

In lite and essential, `definition` is `null` and `examples()` returns `[]`, so code can use them
without checking the edition: `concept.definition ?? '(no definition)'`.

### Relationships (standard and richer)

```dart
final rels = lexicor.related(concept);

// SQL-level type filter — no wasted data transfer
final hypernyms = lexicor.related(concept, type: RelationType.hypernym);

// Or filter the result object
final semantic = rels.semantic;            // Concept-to-Concept links
final lexical  = rels.lexical;             // Word-to-Word links
final antonyms = rels.byType(RelationType.antonym);
```

### Recursive traversal (standard and richer)

```dart
final dog = lexicor.lookup('dog').primary!;
for (final word in lexicor.traverse(dog, RelationType.hypernym, maxDepth: 5)) {
  print('${'  ' * word.depth}${word.word}');
}
// canine
//   carnivore
//     placental
//       ...
```

`traverse` uses a SQLite recursive CTE, so the whole walk is one query. It only accepts
relations where `RelationType.isRecursive` is `true` (hypernym, hyponym, partMeronym, …).

In lite and essential, `related()` and `traverse()` return empty results.

### Flutter Integration

Flutter can't open assets in place, so copy the edition's database to a file once and pass its
path:

```dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:lexicor/lexicor.dart';
import 'package:lexicor_standard/lexicor_standard.dart';
import 'package:path_provider/path_provider.dart';

Future<Lexicor> initLexicor() async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File('${dir.path}/standard.sqlite');

  if (!file.existsSync()) {
    final data = await rootBundle.load(lexicorStandardFlutterAsset);
    await file.writeAsBytes(data.buffer.asUint8List());
  }

  return Lexicor.init(customPath: file.path);
}
```

Each edition package exports its asset key (`lexicorLiteFlutterAsset`,
`lexicorEssentialFlutterAsset`, …).

### SQLite library

Lexicor accepts `sqlite3` 2.x or 3.x; pub picks the newest your project allows.

- **3.x** (default) bundles SQLite through a Dart build hook.
- **2.x** loads the system SQLite instead (`winsqlite3.dll` on Windows, `libsqlite3` on
  macOS/Linux). Use it where build hooks aren't supported, such as Dart analyzer plugins, by
  adding `sqlite3: ^2.9.4` to your own dependencies.

## 📂 License

- **Package license:** MIT. `lexicor` contains no data.
- **Data:** the edition packages are built from the
  [Open English WordNet](https://github.com/x-englishwordnet/sqlite) and licensed
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Apps that ship an edition must credit
  the Open English WordNet project, for example in an About or Licenses screen.
