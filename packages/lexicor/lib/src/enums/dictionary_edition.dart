/// The Lexicor database editions. `lexicor` contains only code; each edition
/// ships in its own package, so apps download and bundle only the data they
/// use. Every edition includes everything in the one before it.
///
/// | Edition       | Package             | Adds                                                  |
/// |---------------|---------------------|-------------------------------------------------------|
/// | [lite]        | `lexicor_lite`      | parts of speech and morphology                        |
/// | [essential]   | `lexicor_essential` | concepts (synsets), domains, synonyms                 |
/// | [standard]    | `lexicor_standard`  | relations, definitions, usage examples                |
/// | [complete]    | `lexicor_complete`  | pronunciations, capitalisation, sense keys and frequencies, ILI/Wikidata links, verb frames, usage notes |
enum DictionaryEdition {
  /// Parts of speech and morphology only: `Lexicor.partsOfSpeech` and
  /// `Lexicor.lemmatize`. Has no concepts, so `Lexicor.lookup` is
  /// unavailable. Requires the `lexicor_lite` package.
  lite('lexicor_lite', 'lite.sqlite'),

  /// Lite plus concepts (WordNet synsets) with domain categories:
  /// `Lexicor.lookup` and `Lexicor.synonyms`. Requires the
  /// `lexicor_essential` package.
  essential('lexicor_essential', 'essential.sqlite'),

  /// Essential plus semantic/lexical relations, definitions and usage
  /// examples. Requires the `lexicor_standard` package.
  standard('lexicor_standard', 'standard.sqlite'),

  /// Standard plus everything else Open English WordNet provides.
  /// Requires the `lexicor_complete` package.
  complete('lexicor_complete', 'complete.sqlite');

  const DictionaryEdition(this.packageName, this.fileName);

  /// The package that ships this edition's database.
  final String packageName;

  /// The database file name under the package's `lib/assets/` folder.
  final String fileName;

  /// Parses an edition name (`lite`, `essential`, `standard`, `complete`);
  /// `null` if unknown.
  static DictionaryEdition? tryParse(String? value) {
    for (final edition in values) {
      if (edition.name == value) return edition;
    }
    return null;
  }
}
