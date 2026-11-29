// lib/src/core/lexicor.dart

import 'dart:io';

import 'package:lexicor/lexicor.dart';
import 'package:lexicor/src/core/asset_locator.dart';
import 'package:lexicor/src/core/lexicor_service.dart';
import 'package:sqlite3/sqlite3.dart';

/// The public entry point for the Lexicor WordNet engine.
///
/// Use [Lexicor.init] to create an instance. Always call [close] when done
/// to release native resources.
///
/// ```dart
/// // Light mode — no definitions (~28 MB asset).
/// final lexicor = await Lexicor.init();
///
/// // Full mode — definitions + usage examples (~40 MB asset).
/// final lexicor = await Lexicor.init(withDefinitions: true);
/// ```
class Lexicor {
  final LexicorService _service;

  Lexicor._(this._service);

  /// Initialises the Lexicor engine.
  ///
  /// **Parameters:**
  /// * [mode]: Whether to load the DB into RAM or stream from disk.
  ///   Defaults to [StorageMode.onDisk].
  /// * [withDefinitions]: When `true`, loads `dictionary_full.sqlite` and
  ///   populates [Concept.definition] and [examples]. Defaults to `false`.
  /// * [customPath]: Overrides the bundled asset path. Required for Flutter —
  ///   pass the file path after copying the asset via `path_provider`.
  ///
  /// **Throws:**
  /// * [FileSystemException] if the asset cannot be resolved without [customPath].
  /// * [SqliteException] if the database file is corrupt or unreadable.
  static Future<Lexicor> init({
    StorageMode mode = StorageMode.onDisk,
    bool withDefinitions = false,
    String? customPath,
  }) async {
    final path = customPath ?? _bundledAssetPath(withDefinitions: withDefinitions);

    // Always open in read-only mode — we never modify the bundled asset.
    final diskDb = sqlite3.open(path, mode: OpenMode.readOnly);

    if (mode == StorageMode.onDisk) {
      return Lexicor._(LexicorService(diskDb, withDefinitions: withDefinitions));
    }

    // Memory mode: copy disk → RAM, then release the disk handle.
    try {
      final memDb = sqlite3.openInMemory();
      await diskDb.backup(memDb, nPage: -1).drain.call();
      diskDb.dispose();
      return Lexicor._(LexicorService(memDb, withDefinitions: withDefinitions));
    } catch (e) {
      diskDb.dispose();
      rethrow;
    }
  }

  /// Opens the Lexicor engine synchronously, reading from disk
  /// ([StorageMode.onDisk]).
  ///
  /// Use this where `await` is not possible, such as inside analyzer rules,
  /// which run synchronously. Opening is fast (a few milliseconds) because
  /// the database is not copied into memory.
  ///
  /// Parameters and exceptions are the same as for [init].
  factory Lexicor.openSync({bool withDefinitions = false, String? customPath}) {
    final path = customPath ?? _bundledAssetPath(withDefinitions: withDefinitions);
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    return Lexicor._(LexicorService(db, withDefinitions: withDefinitions));
  }

  static String _bundledAssetPath({required bool withDefinitions}) {
    final assetName = withDefinitions ? 'dictionary_full.sqlite' : 'dictionary.sqlite';
    final path = locateLexicorAsset(assetName);
    if (path == null) {
      throw FileSystemException(
        "Could not find package asset '$assetName'. In Flutter, copy the asset and pass its "
        "path via 'customPath'. In AOT-compiled tools, run with a "
        '.dart_tool/package_config.json above the executable or pass customPath.',
      );
    }
    return path;
  }

  // ---------------------------------------------------------------------------
  // Core API
  // ---------------------------------------------------------------------------

  /// Looks up [word] and returns a [LookupResult].
  ///
  /// Matching is case-insensitive and morphology is resolved automatically —
  /// *"ran"* also matches *"run"*, *"users"* also matches *"user"*.
  /// Results are LRU-cached so repeated lookups for the same word are free.
  ///
  /// [Concept.definition] is populated only when the instance was created
  /// with `withDefinitions: true`.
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
  /// Returns an empty list when the instance was created with
  /// `withDefinitions: false` (the default). Example sentences are stored in
  /// the full database (`dictionary_full.sqlite`) only.
  ///
  /// ```dart
  /// final lexicor = await Lexicor.init(withDefinitions: true);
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
