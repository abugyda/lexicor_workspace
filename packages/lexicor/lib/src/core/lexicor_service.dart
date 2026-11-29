// sqlite3 3.x deprecates dispose() in favour of close(), but close() doesn't
// exist in 2.x, which analyzer plugins such as archlint must use. dispose()
// works on both, so keep it until 2.x support is dropped.
// ignore_for_file: deprecated_member_use

import 'dart:collection';

import 'package:lexicor/lexicor.dart';
import 'package:lexicor/src/models/concept.dart';
import 'package:sqlite3/sqlite3.dart';

/// SQLite-backed service powering Lexicor.
///
/// All public methods are accessed via the [Lexicor] facade — this class is
/// an internal implementation detail.
class LexicorService(
  Database db, {

  /// Maximum number of words whose base forms are cached.
  final int morphCacheMax = 1024,

  /// Maximum number of lookup results that are cached.
  final int lookupCacheMax = 512,
}) {
  /// Parts of speech that morphology is resolved for. Adjective satellites are
  /// covered by [SpeechPart.adjective] (see [_posIds]).
  static const List<SpeechPart> _morphologyParts = [
    SpeechPart.noun,
    SpeechPart.verb,
    SpeechPart.adjective,
    SpeechPart.adverb,
  ];

  /// WordNet "Morphy" detachment rules: (suffix, replacement) per POS, in the
  /// order WordNet applies them. Adverbs have no rules — only exceptions.
  static const _detachmentRules = <SpeechPart, List<(String, String)>>{
    SpeechPart.noun: [
      ('s', ''),
      ('ses', 's'),
      ('xes', 'x'),
      ('zes', 'z'),
      ('ches', 'ch'),
      ('shes', 'sh'),
      ('men', 'man'),
      ('ies', 'y'),
    ],
    SpeechPart.verb: [
      ('s', ''),
      ('ies', 'y'),
      ('es', 'e'),
      ('es', ''),
      ('ed', 'e'),
      ('ed', ''),
      ('ing', 'e'),
      ('ing', ''),
    ],
    SpeechPart.adjective: [('er', ''), ('est', ''), ('er', 'e'), ('est', 'e')],
  };

  final Database _db = db;

  /// Whether the database has concepts (synsets and senses): every edition
  /// except lite. When `false`, [lookup] throws; use [partsOfSpeech] and
  /// [lemmatize] instead.
  final bool hasConcepts = _hasTable(db, 'synset');

  /// Whether the database has synset definitions (standard and complete
  /// editions). When `false`, [Concept.definition] is always `null`.
  final bool hasDefinitions = _hasColumn(db, 'synset', 'definition');

  /// Whether the database has relation tables (standard and complete
  /// editions). When `false`, [getRelated] and [traverse] return empty lists.
  final bool hasRelations =
      _hasTable(db, 'semantic_relationship') && _hasTable(db, 'lexical_relationship');

  // --- LRU Caches ---

  /// Whether the database has usage examples (standard and complete
  /// editions). When `false`, [getExamples] returns an empty list.
  final bool hasExamples = _hasTable(db, 'sample');

  /// Build information recorded by `tool/build_database.dart`
  /// (`edition`, `source`, `schema_version`). Empty for databases built by
  /// Lexicor 0.2.0 and earlier.
  final Map<String, String> metadata = _readMetadata(db);

  /// Cache for resolved base-form lists (morph resolution).
  final LinkedHashMap<String, List<String>> _morphCache = LinkedHashMap();

  /// Cache for full [LookupResult] objects, keyed by the original query word.
  final LinkedHashMap<String, LookupResult> _lookupCache = LinkedHashMap();

  // --- Prepared Statements (compiled once, reused for lifetime of service) ---

  // Concept statements: only prepared when [hasConcepts] (not in lite).
  PreparedStatement? _lookupStmt;

  PreparedStatement? _synonymsStmt;

  /// Parts of speech of one exact (lowercase) word. Parameters: `text`.
  late final PreparedStatement _partsStmt;

  // Relation statements: only prepared when [hasRelations] (the tables don't
  // exist in the lite and essential editions).
  PreparedStatement? _relatedStmt;

  PreparedStatement? _relatedByTypeStmt;

  /// Recursive CTE statement for hierarchy traversal.
  /// Parameters: [synsetId, typeId, typeId, maxDepth]
  PreparedStatement? _traverseStmt;

  /// WordNet irregular-form exception lists, loaded once at construction:
  /// inflected form → POS id → base forms (e.g. `ran → {v: [run]}`).
  ///
  /// Only ~4.4k rows, and the source tables have no index on the form text,
  /// so an in-memory map is far cheaper than querying per lookup.
  late final Map<String, Map<String, List<String>>> _exceptions;

  /// Only prepared when [hasExamples] (the table doesn't exist in lite or essential).
  PreparedStatement? _examplesStmt;

  /// Opens a service over [db], detecting which edition features it contains.
  this {
    _prepareStatements();
  }

  /// Dispose all prepared statements and close the database connection.
  void close() {
    _lookupStmt?.dispose();
    _relatedStmt?.dispose();
    _relatedByTypeStmt?.dispose();
    _synonymsStmt?.dispose();
    _traverseStmt?.dispose();
    _partsStmt.dispose();
    _examplesStmt?.dispose();
    _db.dispose();
  }

  /// Returns usage example sentences for [concept].
  ///
  /// Returns an empty list when the database has no usage examples (lite and
  /// essential editions).
  List<String> getExamples(Concept concept) {
    if (_examplesStmt == null) return const [];
    final rows = _examplesStmt!.select([_synsetId(concept)]);
    return rows.map((row) => row['text'] as String).toList();
  }

  /// Returns all related words for [concept], optionally filtered by [type].
  ///
  /// When [type] is provided, filtering happens in SQL (more efficient than
  /// post-filtering in Dart).
  ///
  /// Returns an empty list when the database has no relations (lite and essential editions).
  List<RelatedWord> getRelated(Concept concept, [RelationType? type]) {
    final synsetId = _synsetId(concept);
    final related = _relatedStmt;
    final relatedByType = _relatedByTypeStmt;
    if (related == null || relatedByType == null) return const [];

    final rows = type != null
        ? relatedByType.select([synsetId, type.id, synsetId, type.id])
        : related.select([synsetId, synsetId]);

    return rows
        .map(
          (row) => RelatedWord(
            word: row['text'] as String,
            type: RelationType.fromId(row['relationship_type_id'] as int),
            isSemantic: (row['is_semantic'] as int) == 1,
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Returns all words that share the same synset as [concept] (i.e. synonyms
  /// within the exact same sense).
  List<String> getSynonyms(Concept concept) {
    final synonyms = _synonymsStmt;
    if (synonyms == null) return const [];
    final rows = synonyms.select([_synsetId(concept)]);
    return rows.map((row) => row['text'] as String).toList();
  }

  /// Returns the base lemma of [word] for the given [pos].
  ///
  /// Resolution order:
  /// 1. An irregular form from the WordNet exception lists ("ran" → "run").
  /// 2. [word] itself, lowercased, when it is already a lemma of [pos]
  ///    ("seed" stays "seed" rather than becoming "see").
  /// 3. The first suffix-rule candidate that is a lemma of [pos]
  ///    ("users" → "user", "boxes" → "box", "baked" → "bake").
  ///
  /// Falls back to [word] itself when nothing matches.
  String lemmatize(String word, SpeechPart pos) {
    final lemmas = _lemmasFor(word.toLowerCase(), pos);
    return lemmas.isEmpty ? word : lemmas.first;
  }

  /// Morphology-aware concept lookup with LRU result caching.
  ///
  /// Throws [UnsupportedError] in the lite edition, which has no concepts.
  LookupResult lookup(String word) {
    final lookupStmt = _lookupStmt;
    if (lookupStmt == null) throw UnsupportedError(_noConcepts('lookup'));
    if (_lookupCache.containsKey(word)) return _lookupCache[word]!;

    final forms = _resolveBaseForms(word);
    final concepts = <Concept>[];
    final seenIds = <int>{};

    for (final form in forms) {
      for (final row in lookupStmt.select([form])) {
        final id = row['id'] as int;
        if (!seenIds.add(id)) continue;

        concepts.add(
          ConceptImpl(
            id: id,
            part: SpeechPart.fromId(row['part_of_speech_id'] as String),
            category: DomainCategory.fromId(row['domain_category_id'] as int),
            definition: hasDefinitions ? row['definition'] as String? : null,
          ),
        );
      }
    }

    final result = LookupResult(query: word, resolvedForms: forms, concepts: concepts);
    _evict(_lookupCache, lookupCacheMax);
    _lookupCache[word] = result;
    return result;
  }

  /// Looks up multiple words in one call, returning a map of word → result.
  ///
  /// Results for repeated words are served from the lookup cache — no extra
  /// DB round-trips.
  Map<String, LookupResult> lookupBatch(List<String> words) => {
    for (final w in words) w: lookup(w),
  };

  /// Every part of speech [word] can be, morphology included: "users" is a
  /// noun because "user" is, "fetches" a verb because "fetch" is. Works in
  /// every edition. Empty when the word is unknown.
  Set<SpeechPart> partsOfSpeech(String word) => {
    for (final form in _resolveBaseForms(word))
      for (final id in _partsOf(form)) SpeechPart.fromId(id),
  };

  /// Recursively walks the [type] relation from [concept] up to [maxDepth] hops.
  ///
  /// Only meaningful for relations where [RelationType.isRecursive] is `true`
  /// (e.g. [RelationType.hypernym], [RelationType.hyponym]). The [RelatedWord.depth] field
  /// on each [RelatedWord] indicates how many hops away the word is.
  ///
  /// Returns an empty list when the database has no relations (lite and essential editions).
  ///
  /// Throws [ArgumentError] if [type] is not a recursive relation.
  List<RelatedWord> traverse(Concept concept, RelationType type, {int maxDepth = 5}) {
    if (!type.isRecursive) {
      throw ArgumentError(
        'RelationType.${type.name} (id: ${type.id}) is not recursive — '
        'traversal is only supported for relations where isRecursive is true '
        '(e.g. hypernym, hyponym, partMeronym).',
      );
    }

    final synsetId = _synsetId(concept);
    final traverseStmt = _traverseStmt;
    if (traverseStmt == null) return const [];
    final rows = traverseStmt.select([synsetId, type.id, type.id, maxDepth]);

    return rows
        .map(
          (row) => RelatedWord(
            word: row['text'] as String,
            type: type,
            isSemantic: true, // traverse only follows semantic links
            depth: row['depth'] as int,
          ),
        )
        .toList();
  }

  /// LRU eviction: removes the oldest entry when the cache is full.
  void _evict<K, V>(LinkedHashMap<K, V> cache, int max) {
    if (cache.length >= max) cache.remove(cache.keys.first);
  }

  bool _isLemma(String text, SpeechPart pos) {
    final (first, second) = _posIds(pos);
    final parts = _partsOf(text);
    return parts.contains(first) || parts.contains(second);
  }

  /// Base forms of the lowercased [form] for [pos], best first. Empty when
  /// [form] is already a lemma of [pos] or nothing matches.
  ///
  /// Irregular exceptions win outright (as in WordNet). Otherwise, when [form]
  /// is itself a lemma of [pos], suffix rules are skipped so base words such as
  /// "seed" or "bed" are not stripped into "see" / "be".
  List<String> _lemmasFor(String form, SpeechPart pos) {
    final key = pos == SpeechPart.adjectiveSatellite ? SpeechPart.adjective : pos;

    final irregular = _exceptions[form]?[key.id];
    if (irregular != null && irregular.isNotEmpty) return irregular;

    if (_isLemma(form, key)) return [form];

    final lemmas = <String>[];
    for (final (suffix, replacement) in _detachmentRules[key] ?? const <(String, String)>[]) {
      if (!form.endsWith(suffix) || form.length <= suffix.length) continue;
      final candidate = form.substring(0, form.length - suffix.length) + replacement;
      if (candidate == form || lemmas.contains(candidate)) continue;
      if (_isLemma(candidate, key)) lemmas.add(candidate);
    }
    return lemmas;
  }

  /// Part-of-speech ids of one exact lowercase word (`n`, `v`, `a`, `s`, `r`).
  Set<String> _partsOf(String text) {
    final rows = _partsStmt.select([text]);
    if (hasConcepts) return {for (final row in rows) row['part'] as String};
    return rows.isEmpty ? const {} : (rows.first['parts'] as String).split(',').toSet();
  }

  void _prepareConceptStatements() {
    // Concept lookup — conditionally includes definition column.
    //
    // All `text` columns are stored lowercase and callers lowercase the query,
    // so plain `=` is used: `COLLATE NOCASE` would bypass `idx_word_text` and
    // force a full scan of the word table (~5 ms instead of ~10 µs).
    final defColumn = hasDefinitions ? ', s.definition' : '';
    _lookupStmt = _db.prepare('''
      SELECT s.id, s.part_of_speech_id, s.domain_category_id$defColumn
      FROM synset s
      JOIN sense se ON s.id = se.synset_id
      JOIN word w ON se.word_id = w.id
      WHERE w.text = ?
      ORDER BY se.sense_sort_order ASC
    ''');

    // Synonyms: all words that share the same synset as the given concept.
    // Parameters: [synsetId]
    _synonymsStmt = _db.prepare('''
      SELECT DISTINCT w.text
      FROM sense se
      JOIN word w ON se.word_id = w.id
      WHERE se.synset_id = ?
      ORDER BY se.sense_sort_order ASC
    ''');

    // Relations (standard and complete editions only).
    if (hasRelations) {
      // All relationships for a concept (no type filter).
      _relatedStmt = _db.prepare('''
        SELECT w.text, rel.relationship_type_id, 1 AS is_semantic
        FROM semantic_relationship rel
        JOIN sense target_s ON rel.target_synset_id = target_s.synset_id
        JOIN word w ON target_s.word_id = w.id
        WHERE rel.source_synset_id = ?
        UNION ALL
        SELECT w.text, lex_rel.relationship_type_id, 0 AS is_semantic
        FROM sense source_s
        JOIN lexical_relationship lex_rel ON source_s.id = lex_rel.source_sense_id
        JOIN sense target_s ON lex_rel.target_sense_id = target_s.id
        JOIN word w ON target_s.word_id = w.id
        WHERE source_s.synset_id = ?
      ''');

      // Relationships filtered by type in SQL — avoids fetching unneeded rows.
      // Parameters: [synsetId, typeId, synsetId, typeId]
      _relatedByTypeStmt = _db.prepare('''
        SELECT w.text, rel.relationship_type_id, 1 AS is_semantic
        FROM semantic_relationship rel
        JOIN sense target_s ON rel.target_synset_id = target_s.synset_id
        JOIN word w ON target_s.word_id = w.id
        WHERE rel.source_synset_id = ? AND rel.relationship_type_id = ?
        UNION ALL
        SELECT w.text, lex_rel.relationship_type_id, 0 AS is_semantic
        FROM sense source_s
        JOIN lexical_relationship lex_rel ON source_s.id = lex_rel.source_sense_id
        JOIN sense target_s ON lex_rel.target_sense_id = target_s.id
        JOIN word w ON target_s.word_id = w.id
        WHERE source_s.synset_id = ? AND lex_rel.relationship_type_id = ?
      ''');

      // Recursive hierarchy traversal via recursive CTE.
      // Parameters: [synsetId, typeId, typeId, maxDepth]
      //
      // Only follows semantic (synset-level) relations — lexical relations are
      // word-level and don't form hierarchies worth traversing recursively.
      _traverseStmt = _db.prepare('''
        WITH RECURSIVE chain(synset_id, depth) AS (
          SELECT target_synset_id, 1
          FROM semantic_relationship
          WHERE source_synset_id = ? AND relationship_type_id = ?
          UNION ALL
          SELECT sr.target_synset_id, chain.depth + 1
          FROM semantic_relationship sr
          JOIN chain ON sr.source_synset_id = chain.synset_id
          WHERE sr.relationship_type_id = ? AND chain.depth < ?
        )
        SELECT DISTINCT w.text, chain.depth
        FROM chain
        JOIN sense se ON chain.synset_id = se.synset_id
        JOIN word w ON se.word_id = w.id
        ORDER BY chain.depth ASC, w.text ASC
      ''');
    }

    // Usage examples — only prepared when the sample table exists.
    if (hasExamples) {
      _examplesStmt = _db.prepare('''
        SELECT text FROM sample WHERE synset_id = ? ORDER BY id ASC
      ''');
    }
  }

  void _prepareStatements() {
    // 1. Concept statements (every edition except lite).
    if (hasConcepts) _prepareConceptStatements();

    // 2. Parts of speech of a single word, from either schema.
    _partsStmt = hasConcepts
        ? _db.prepare('''
            SELECT DISTINCT s.part_of_speech_id AS part
            FROM word w
            JOIN sense se ON se.word_id = w.id
            JOIN synset s ON s.id = se.synset_id
            WHERE w.text = ?
          ''')
        : _db.prepare('SELECT parts FROM lemma WHERE text = ?');

    // 3. Irregular inflections from the WordNet exception lists
    //    (e.g. "went" → go/v, "better" → good/a).
    final exceptions = <String, Map<String, List<String>>>{};
    final exceptionRows = hasConcepts
        ? _db.select('''
            SELECT mf.text AS form, w.text AS lemma, wm.part_of_speech_id AS pos
            FROM morphological_form mf
            JOIN word_morphology wm ON mf.id = wm.morphological_form_id
            JOIN word w ON wm.word_id = w.id
          ''')
        : _db.select('SELECT form, lemma, part_of_speech_id AS pos FROM irregular_form');
    for (final row in exceptionRows) {
      final lemmas = exceptions
          .putIfAbsent(row['form'] as String, () => {})
          .putIfAbsent(row['pos'] as String, () => []);
      final lemma = row['lemma'] as String;
      if (!lemmas.contains(lemma)) lemmas.add(lemma);
    }
    _exceptions = exceptions;
  }

  /// Resolves all base forms for [word] across every part of speech, with
  /// caching. The lowercased query is always first.
  ///
  /// Example: `"fetches"` → `["fetches", "fetch"]`,
  /// `"loading"` → `["loading", "load"]` (noun "loading" + verb "load").
  List<String> _resolveBaseForms(String word) {
    final form = word.toLowerCase();
    if (_morphCache.containsKey(form)) return _morphCache[form]!;

    final forms = <String>{form};
    for (final pos in _morphologyParts) {
      forms.addAll(_lemmasFor(form, pos));
    }

    final result = forms.toList();
    _evict(_morphCache, morphCacheMax);
    _morphCache[form] = result;
    return result;
  }

  int _synsetId(Concept concept) {
    if (concept is! ConceptImpl) {
      throw ArgumentError('Invalid Concept: use an object returned by lookup().');
    }
    return concept.id;
  }

  static bool _hasColumn(Database db, String table, String column) =>
      db.select('PRAGMA table_info($table)').any((row) => row['name'] == column);

  static bool _hasTable(Database db, String table) => db.select(
    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
    [table],
  ).isNotEmpty;

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static String _noConcepts(String method) =>
      '$method() needs concepts, which the lite edition does not have. Use partsOfSpeech() '
      'or lemmatize(), or open the essential edition or richer (add lexicor_essential).';

  /// Synset POS ids to match for [pos]: adjectives also match satellites.
  static (String, String) _posIds(SpeechPart pos) => switch (pos) {
    SpeechPart.adjective ||
    SpeechPart.adjectiveSatellite => (SpeechPart.adjective.id, SpeechPart.adjectiveSatellite.id),
    _ => (pos.id, pos.id),
  };

  static Map<String, String> _readMetadata(Database db) {
    if (!_hasTable(db, 'lexicor_metadata')) return const {};
    return {
      for (final row in db.select('SELECT key, value FROM lexicor_metadata'))
        row['key'] as String: row['value'] as String,
    };
  }
}
