# lexicor_complete

The **complete** edition database (56.0 MB) for [Lexicor](https://pub.dev/packages/lexicor), the
offline Open English WordNet library for Dart.

This package contains only data; the API is in `lexicor`. It provides:

- Everything in `lexicor_standard`
- Pronunciations (IPA, GB/US variants)
- Original capitalisation of words ("Paris", not "paris")
- WordNet sense keys and corpus sense frequencies
- Interlingual index (ILI) and Wikidata links
- Verb frames and templates, adjective positions, usage notes, example sources

Good for: Research and tools that need the full resource.

## Usage

```yaml
dependencies:
  lexicor: ^0.3.0
  lexicor_complete: ^0.3.0
```

```dart
import 'package:lexicor/lexicor.dart';

// Opens the installed edition; pass `edition:` to choose one explicitly.
final lexicor = await Lexicor.init(edition: DictionaryEdition.complete);
```

## Editions

Each edition includes everything in the one above it. Add exactly one.

| Package | Size | Includes |
|---|---|---|
| `lexicor_lite` | 2.9 MB | parts of speech and lemmatization |
| `lexicor_essential` | 19.5 MB | + concepts (synsets), domains, synonyms |
| `lexicor_standard` | 37.7 MB | + relations, definitions, usage examples |
| `lexicor_complete` | 56.0 MB | + pronunciations, capitalisation, sense keys and frequencies, ILI/Wikidata links, verb frames, usage notes |

See the [Lexicor README](https://pub.dev/packages/lexicor) for the full API and for Flutter setup.

## License

The Dart code is MIT licensed. The database is derived from the
[Open English WordNet](https://en-word.net/) and licensed
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/): apps that ship it must credit the
Open English WordNet project, for example in an About or Licenses screen.
