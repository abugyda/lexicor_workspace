# lexicor_standard

The **standard** edition database (37.7 MB) for [Lexicor](https://pub.dev/packages/lexicor), the
offline Open English WordNet library for Dart.

This package contains only data; the API is in `lexicor`. It provides:

- Everything in `lexicor_essential`
- Semantic and lexical relations (`related()`, `traverse()`)
- Definitions (`Concept.definition`)
- Usage examples (`examples()`)

Good for: Dictionaries, NLP and most general use.

## Usage

```yaml
dependencies:
  lexicor: ^0.3.0
  lexicor_standard: ^0.3.0
```

```dart
import 'package:lexicor/lexicor.dart';

// Opens the installed edition; pass `edition:` to choose one explicitly.
final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);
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
