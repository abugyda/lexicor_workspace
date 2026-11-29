// sqlite3 3.x deprecates dispose() in favour of close(), but close() doesn't
// exist in 2.x, which analyzer plugins such as archlint must use.
// ignore_for_file: deprecated_member_use

import 'dart:io';

import 'package:lexicor/lexicor.dart';
import 'package:lexicor/src/core/asset_locator.dart';
import 'package:lexicor/src/core/lexicor_service.dart';
import 'package:sqlite3/sqlite3.dart';

/// The public entry point for the Lexicor WordNet engine.
///
/// `lexicor` contains only code: add one edition package for the data
/// (`lexicor_lite`, `lexicor_essential`, `lexicor_standard` or
/// `lexicor_complete`). Use [Lexicor.init] (or [Lexicor.openSync]) to open it,
/// and call [close] when done to release native resources.
///
/// ```dart
/// // Opens whichever edition package you added.
/// final lexicor = await Lexicor.init();
///
/// // Or choose one explicitly.
/// final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);
/// ```
class Lexicor._(final LexicorService _service) {
  /// The Lexicor database schema this version of the library reads. Databases
  /// record theirs in `lexicor_metadata.schema_version`.
  static const supportedSchemaVersion = '1';

  /// Editions in the order [init] tries them when no edition is given:
  /// the richest one installed wins.
  static const List<DictionaryEdition> _detectionOrder = [
    DictionaryEdition.complete,
    DictionaryEdition.standard,
    DictionaryEdition.essential,
    DictionaryEdition.lite,
  ];

  /// Initialises the Lexicor engine.
  ///
  /// **Parameters:**
  /// * [mode]: Whether to load the DB into RAM or stream from disk.
  ///   Defaults to [StorageMode.onDisk].
  /// * [edition]: Which edition to open. Its package (for example
  ///   `lexicor_standard`) must be in your dependencies. When omitted, the
  ///   richest installed edition is opened.
  /// * [customPath]: Opens this database file instead of locating an edition
  ///   package. Required for Flutter — copy the asset via `path_provider` and
  ///   pass its path. Features are detected from the file itself, so [edition]
  ///   is ignored when this is set.
  ///
  /// **Throws:**
  /// * [FileSystemException] if no matching edition package can be found.
  /// * [UnsupportedError] if the database was built for a different Lexicor
  ///   schema version.
  /// * [SqliteException] if the database file is corrupt or unreadable.
  static Future<Lexicor> init({
    StorageMode mode = StorageMode.onDisk,
    DictionaryEdition? edition,
    String? customPath,
  }) async {
    final path = customPath ?? _bundledAssetPath(edition);

    // Always open in read-only mode — we never modify the bundled asset.
    final diskDb = sqlite3.open(path, mode: OpenMode.readOnly);

    if (mode == StorageMode.onDisk) return Lexicor._open(diskDb);

    // Memory mode: copy disk → RAM, then release the disk handle.
    final memDb = sqlite3.openInMemory();
    try {
      await diskDb.backup(memDb, nPage: -1).drain.call();
    } on Object {
      memDb.dispose();
      rethrow;
    } finally {
      diskDb.dispose();
    }
    return Lexicor._open(memDb);
  }

  /// Opens the Lexicor engine synchronously, reading from disk
  /// ([StorageMode.onDisk]).
  ///
  /// Use this where `await` is not possible, such as inside analyzer rules,
  /// which run synchronously. Opening is fast (a few milliseconds) because
  /// the database is not copied into memory.
  ///
  /// Parameters and exceptions are the same as for [init].
  factory openSync({DictionaryEdition? edition, String? customPath}) {
    final path = customPath ?? _bundledAssetPath(edition);
    return Lexicor._open(sqlite3.open(path, mode: OpenMode.readOnly));
  }

  factory _open(Database db) {
    final service = LexicorService(db);
    final schema = service.metadata['schema_version'];
    if (schema != null && schema != supportedSchemaVersion) {
      service.close();
      throw UnsupportedError(
        'This Lexicor database uses schema version $schema, but this version of lexicor reads '
        'version $supportedSchemaVersion. Use matching versions of lexicor and the edition package.',
      );
    }
    return Lexicor._(service);
  }

  static String _bundledAssetPath(DictionaryEdition? edition) {
    final locator = AssetLocator();
    for (final candidate in edition == null ? _detectionOrder : [edition]) {
      final path = locator.locate(candidate.packageName, candidate.fileName);
      if (path != null) return path;
    }

    final problem = edition == null
        ? 'Could not find any Lexicor edition package. lexicor contains only code: add one of '
              '${_detectionOrder.reversed.map((e) => '`${e.packageName}`').join(', ')} '
              'to your dependencies. '
        : "Could not find the ${edition.name} edition database '${edition.fileName}'. "
              'It ships in the `${edition.packageName}` package: add it to your dependencies. ';
    throw FileSystemException(
      '$problem'
      "In Flutter, copy the asset to a file and pass its path via 'customPath'. In AOT-compiled "
      'tools, run with a .dart_tool/package_config.json above the executable or pass customPath.',
    );
  }

  // ---------------------------------------------------------------------------
  // Database information
  // ---------------------------------------------------------------------------

  /// The edition of the opened database.
  ///
  /// Read from the database's build metadata; for databases without metadata
  /// (built by Lexicor 0.2.0 or earlier) it is inferred from the tables.
  DictionaryEdition get edition {
    final recorded = DictionaryEdition.tryParse(_service.metadata['edition']);
    if (recorded != null) return recorded;
    if (!_service.hasConcepts) return DictionaryEdition.lite;
    return _service.hasRelations && _service.hasDefinitions
        ? DictionaryEdition.standard
        : DictionaryEdition.essential;
  }

  /// The Open English WordNet build the database was made from, for example
  /// `oewn-plus-2026-sqlite-3.0.1`, or `null` if it wasn't recorded.
  String? get dataSource => _service.metadata['source'];

  /// Whether the database has concepts: every edition except lite. Without
  /// them [lookup], [lookupBatch] throw [UnsupportedError]; [partsOfSpeech]
  /// and [lemmatize] work in every edition.
  bool get hasConcepts => _service.hasConcepts;

  /// Whether [related] and [traverse] can return results (standard and
  /// complete editions).
  bool get hasRelations => _service.hasRelations;

  /// Whether [Concept.definition] is populated (standard and complete editions).
  bool get hasDefinitions => _service.hasDefinitions;

  /// Whether [examples] can return results (standard and complete editions).
  bool get hasExamples => _service.hasExamples;

  // ---------------------------------------------------------------------------
  // Word classes (every edition)
  // ---------------------------------------------------------------------------

  /// Every part of speech [word] can be, with morphology resolved: "users" is
  /// a noun because "user" is, "fetches" a verb because "fetch" is.
  ///
  /// Works in every edition, including lite. Empty when the word is unknown.
  ///
  /// ```dart
  /// lexicor.partsOfSpeech('fetches'); // {SpeechPart.noun, SpeechPart.verb}
  /// ```
  Set<SpeechPart> partsOfSpeech(String word) => _service.partsOfSpeech(word);

  // ---------------------------------------------------------------------------
  // Concepts (essential edition or richer)
  // ---------------------------------------------------------------------------

  /// Looks up [word] and returns a [LookupResult].
  ///
  /// Matching is case-insensitive and morphology is resolved automatically —
  /// *"ran"* also matches *"run"*, *"users"* also matches *"user"*.
  /// Results are LRU-cached so repeated lookups for the same word are free.
  ///
  /// [Concept.definition] is populated only in the standard and complete
  /// editions (see [hasDefinitions]).
  ///
  /// Throws [UnsupportedError] in the lite edition, which has no concepts
  /// (see [hasConcepts]); use [partsOfSpeech] there.
  LookupResult lookup(String word) => _service.lookup(word);

  /// Looks up every word in [words] and returns a `word → result` map.
  ///
  /// Words already in the lookup cache are not re-queried. Useful for batch
  /// NLP pipelines.
  ///
  /// ```dart
  /// final results = lexicor.lookupBatch(['run', 'walk', 'swim']);
  /// results['run']?.concepts.length; // e.g. 15
  /// ```
  Map<String, LookupResult> lookupBatch(List<String> words) => _service.lookupBatch(words);

  /// Returns words related to [concept].
  ///
  /// Pass [type] to restrict results to a single [RelationType]. The filter
  /// runs in SQL — no wasted data transfer.
  ///
  /// Empty in the lite and essential editions, which have no relations (see
  /// [hasRelations]).
  ///
  /// ```dart
  /// final hypernyms = lexicor.related(concept, type: RelationType.hypernym);
  /// ```
  RelationResult related(Concept concept, {RelationType? type}) =>
      RelationResult(_service.getRelated(concept, type));

  /// Returns all words that share the same synset as [concept].
  ///
  /// These are strict synonyms — words that carry the exact same meaning in
  /// the same context. For broader similarity, use
  /// `related(concept, type: RelationType.similar)`.
  ///
  /// ```dart
  /// final syns = lexicor.synonyms(concept); // e.g. ['car', 'auto', 'automobile']
  /// ```
  List<String> synonyms(Concept concept) => _service.getSynonyms(concept);

  /// Recursively walks the [type] relation from [concept] up to [maxDepth] hops.
  ///
  /// Only valid for relations where [RelationType.isRecursive] is `true`
  /// (e.g. [RelationType.hypernym], [RelationType.hyponym],
  /// [RelationType.partMeronym]). Uses a SQLite recursive CTE — the entire
  /// traversal is done in a single DB call.
  ///
  /// Each [RelatedWord] in the result carries a [RelatedWord.depth] value
  /// indicating how many hops away it is from [concept].
  ///
  /// Empty in the lite and essential editions, which have no relations (see
  /// [hasRelations]).
  ///
  /// ```dart
  /// final chain = lexicor.traverse(concept, RelationType.hypernym);
  /// for (final word in chain) {
  ///   print('${'  ' * word.depth}${word.word}'); // indented hierarchy
  /// }
  /// ```
  ///
  /// Throws [ArgumentError] if [type] is not a recursive relation.
  List<RelatedWord> traverse(Concept concept, RelationType type, {int maxDepth = 5}) =>
      _service.traverse(concept, type, maxDepth: maxDepth);

  /// Returns usage example sentences for [concept].
  ///
  /// Returns an empty list in the lite and essential editions; usage examples ship in the
  /// standard and complete editions (see [hasExamples]).
  ///
  /// ```dart
  /// final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);
  /// final examples = lexicor.examples(concept);
  /// // e.g. ["she ran to the store", "he ran the marathon"]
  /// ```
  List<String> examples(Concept concept) => _service.getExamples(concept);

  // ---------------------------------------------------------------------------
  // Morphology
  // ---------------------------------------------------------------------------

  /// Returns the base lemma of [word] for a specific [pos].
  ///
  /// Irregular forms come from the WordNet exception lists; regular forms are
  /// resolved with WordNet's suffix rules. A word that is already a lemma of
  /// [pos] is returned unchanged. Falls back to [word] when nothing matches.
  ///
  /// ```dart
  /// lexicor.lemmatize('ran', SpeechPart.verb);          // 'run'
  /// lexicor.lemmatize('better', SpeechPart.adjective);  // 'good'
  /// lexicor.lemmatize('repositories', SpeechPart.noun); // 'repository'
  /// lexicor.lemmatize('seed', SpeechPart.verb);         // 'seed'
  /// ```
  ///
  /// For general use, prefer [lookup] which handles lemmatisation
  /// automatically and returns full concept data.
  String lemmatize(String word, SpeechPart pos) => _service.lemmatize(word, pos);

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  /// Closes the instance and releases all native resources.
  void close() => _service.close();
}
