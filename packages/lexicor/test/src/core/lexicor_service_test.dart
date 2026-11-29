// test/src/core/lexicor_service_test.dart

import 'package:lexicor/lexicor.dart';
import 'package:lexicor/src/core/lexicor_service.dart';
import 'package:lexicor/src/models/concept.dart';
import 'package:test/test.dart';

import '../../utils/test_db.dart';

void main() {
  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  LexicorService makeService({
    bool withSamples = false,
    bool essential = false,
    bool lite = false,
  }) {
    return LexicorService(
      createTestDatabase(withSamples: withSamples, essential: essential, lite: lite),
    );
  }

  // ---------------------------------------------------------------------------
  // Lookup
  // ---------------------------------------------------------------------------
  group('lookup', () {
    late LexicorService service;
    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('returns results for an exact match', () {
      final result = service.lookup('run');
      expect(result.query, 'run');
      expect(result.concepts, isNotEmpty);
      expect(result.concepts.first.part, SpeechPart.verb);
    });

    test('resolves morphology — ran → run', () {
      final result = service.lookup('ran');
      expect(result.resolvedForms, contains('run'));
      expect(result.concepts, isNotEmpty);
      expect(result.concepts.any((c) => (c as ConceptImpl).id == 100), isTrue);
    });

    test('resolves regular inflections via suffix rules', () {
      expect(service.lookup('users').resolvedForms, ['users', 'user']);
      expect(service.lookup('boxes').resolvedForms, contains('box'));
      expect(service.lookup('baked').resolvedForms, contains('bake'));
      expect(service.lookup('flies').resolvedForms, contains('fly'));
      expect(service.lookup('runs').concepts.first.part, SpeechPart.verb);
    });

    test('resolves comparative adjectives, including satellites', () {
      expect(service.lookup('faster').resolvedForms, contains('fast'));
      expect(service.lookup('tallest').concepts, isNotEmpty);
    });

    test('combines analyses across parts of speech', () {
      // 'loading' is a noun lemma itself and also inflects the verb 'load'.
      final result = service.lookup('loading');
      expect(result.resolvedForms, containsAll(['loading', 'load']));
      expect(result.concepts.map((c) => c.part), containsAll([SpeechPart.noun, SpeechPart.verb]));
    });

    test('does not strip words that are already lemmas', () {
      // 'seed' is a verb lemma, so the -ed rule must not turn it into 'see'.
      expect(service.lookup('seed').resolvedForms, ['seed']);
    });

    test('is case-insensitive', () {
      final result = service.lookup('Users');
      expect(result.query, 'Users');
      expect(result.resolvedForms, ['users', 'user']);
      expect(result.concepts, isNotEmpty);
    });

    test('returns empty for an unknown word', () {
      final result = service.lookup('xyz');
      expect(result.isEmpty, isTrue);
      expect(result.resolvedForms, equals(['xyz']));
    });

    test('caches results — second call does not hit the DB', () {
      // Call twice; if caching is broken this can expose a dispose issue.
      final r1 = service.lookup('run');
      final r2 = service.lookup('run');
      expect(identical(r1, r2), isTrue, reason: 'Should return the cached instance');
    });
  });

  // ---------------------------------------------------------------------------
  // lookupBatch
  // ---------------------------------------------------------------------------
  group('lookupBatch', () {
    late LexicorService service;
    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('returns a result for every requested word', () {
      final results = service.lookupBatch(['run', 'sprint', 'xyz']);
      expect(results.keys, containsAll(['run', 'sprint', 'xyz']));
      expect(results['run']!.isNotEmpty, isTrue);
      expect(results['xyz']!.isEmpty, isTrue);
    });

    test('repeated words are served from cache', () {
      final batch = service.lookupBatch(['run', 'run', 'sprint']);
      // Both 'run' entries should be the same cached instance.
      expect(identical(batch['run'], service.lookup('run')), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // getRelated
  // ---------------------------------------------------------------------------
  group('getRelated', () {
    late LexicorService service;
    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('returns semantic hypernym', () {
      final concept = service.lookup('run').concepts.first;
      final relations = service.getRelated(concept);
      final hypernym = relations.firstWhere((r) => r.type == RelationType.hypernym);
      expect(hypernym.word, 'move');
      expect(hypernym.isSemantic, isTrue);
    });

    test('filters by type in SQL — returns only requested type', () {
      final concept = service.lookup('run').concepts.first;
      final only = service.getRelated(concept, RelationType.hypernym);
      expect(only, isNotEmpty);
      expect(only.every((r) => r.type == RelationType.hypernym), isTrue);
    });

    test('returns lexical antonym', () {
      final concept = service.lookup('fast').concepts.first;
      final rels = service.getRelated(concept, RelationType.antonym);
      expect(rels, isNotEmpty);
      expect(rels.first.word, 'slow');
      expect(rels.first.isSemantic, isFalse);
    });

    test('depth is always 1 for direct relations', () {
      final concept = service.lookup('run').concepts.first;
      final rels = service.getRelated(concept);
      expect(rels.every((r) => r.depth == 1), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // synonyms
  // ---------------------------------------------------------------------------
  group('getSynonyms', () {
    late LexicorService service;
    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('returns all words in the same synset', () {
      // synset 100 contains 'run' (word 1) and 'jog' (word 7)
      final concept = service.lookup('run').concepts.first;
      final syns = service.getSynonyms(concept);
      expect(syns, containsAll(['run', 'jog']));
    });

    test('returns at least the word itself', () {
      final concept = service.lookup('move').concepts.first;
      final syns = service.getSynonyms(concept);
      expect(syns, contains('move'));
    });
  });

  // ---------------------------------------------------------------------------
  // traverse
  // ---------------------------------------------------------------------------
  group('traverse', () {
    late LexicorService service;
    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('walks hypernym chain and returns correct depths', () {
      // run(100) --hypernym--> move(101) --hypernym--> locomote(103)
      final concept = service.lookup('run').concepts.first;
      final chain = service.traverse(concept, RelationType.hypernym, maxDepth: 5);

      final words = chain.map((r) => r.word).toList();
      expect(words, containsAll(['move', 'locomote']));

      final moveEntry = chain.firstWhere((r) => r.word == 'move');
      final locomoteEntry = chain.firstWhere((r) => r.word == 'locomote');
      expect(moveEntry.depth, 1);
      expect(locomoteEntry.depth, 2);
    });

    test('respects maxDepth — stops at the specified level', () {
      final concept = service.lookup('run').concepts.first;
      final chain = service.traverse(concept, RelationType.hypernym, maxDepth: 1);
      expect(chain.every((r) => r.depth <= 1), isTrue);
      // Should not reach locomote at depth 2
      expect(chain.any((r) => r.word == 'locomote'), isFalse);
    });

    test('all results have isSemantic = true', () {
      final concept = service.lookup('run').concepts.first;
      final chain = service.traverse(concept, RelationType.hypernym);
      expect(chain.every((r) => r.isSemantic), isTrue);
    });

    test('throws ArgumentError for non-recursive relation type', () {
      final concept = service.lookup('run').concepts.first;
      expect(() => service.traverse(concept, RelationType.antonym), throwsArgumentError);
    });

    test('returns empty list when no relations exist', () {
      // locomote(103) has no further hypernyms in test data
      final concept = service.lookup('locomote').concepts.first;
      final chain = service.traverse(concept, RelationType.hypernym);
      expect(chain, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // examples
  // ---------------------------------------------------------------------------
  group('getExamples', () {
    test('returns an empty list in the essential edition', () {
      final service = makeService(essential: true);
      addTearDown(service.close);
      final concept = service.lookup('run').concepts.first;
      expect(service.getExamples(concept), isEmpty);
    });

    test('returns usage sentences when the database has examples', () {
      final service = makeService(withSamples: true);
      addTearDown(service.close);
      final concept = service.lookup('run').concepts.first;
      final examples = service.getExamples(concept);
      expect(examples, isNotEmpty);
      expect(examples, contains('she ran to catch the bus'));
    });
  });

  // ---------------------------------------------------------------------------
  // definitions
  // ---------------------------------------------------------------------------
  group('definitions', () {
    test('concept.definition is null in the essential edition', () {
      final service = makeService(essential: true);
      addTearDown(service.close);
      final concept = service.lookup('run').concepts.first;
      expect(concept.definition, isNull);
    });

    test('concept.definition is populated when the database has definitions', () {
      final service = makeService();
      addTearDown(service.close);
      final concept = service.lookup('run').concepts.first;
      expect(concept.definition, isNotNull);
      expect(concept.definition, contains('feet'));
    });
  });

  // ---------------------------------------------------------------------------
  // editions: features are detected from the database
  // ---------------------------------------------------------------------------
  group('edition detection', () {
    test('standard-shaped database has relations, definitions and examples', () {
      final service = makeService();
      addTearDown(service.close);
      expect(service.hasRelations, isTrue);
      expect(service.hasDefinitions, isTrue);
      expect(service.hasExamples, isTrue);
      expect(service.metadata, isEmpty);
    });

    test('essential database opens without relation tables', () {
      final service = makeService(essential: true);
      addTearDown(service.close);

      expect(service.hasRelations, isFalse);
      expect(service.hasDefinitions, isFalse);
      expect(service.hasExamples, isFalse);

      // Lookup, synonyms and morphology still work.
      final concept = service.lookup('ran').concepts.first;
      expect(service.lookup('users').resolvedForms, ['users', 'user']);
      expect(service.getSynonyms(concept), containsAll(['run', 'jog']));

      // Relation APIs return empty results instead of failing.
      expect(service.getRelated(concept), isEmpty);
      expect(service.getRelated(concept, RelationType.hypernym), isEmpty);
      expect(service.traverse(concept, RelationType.hypernym), isEmpty);
    });

    test('traverse still rejects non-recursive relations in the essential edition', () {
      final service = makeService(essential: true);
      addTearDown(service.close);
      final concept = service.lookup('run').concepts.first;
      expect(() => service.traverse(concept, RelationType.antonym), throwsArgumentError);
    });

    test('reads build metadata when present', () {
      final service = LexicorService(
        createTestDatabase(metadata: {'edition': 'standard', 'source': 'oewn-test'}),
      );
      addTearDown(service.close);
      expect(service.metadata, {'edition': 'standard', 'source': 'oewn-test'});
    });
  });

  // ---------------------------------------------------------------------------
  // partsOfSpeech (every edition)
  // ---------------------------------------------------------------------------
  group('partsOfSpeech', () {
    test('resolves morphology before classifying', () {
      final service = makeService();
      addTearDown(service.close);
      expect(service.partsOfSpeech('users'), {SpeechPart.noun});
      expect(service.partsOfSpeech('ran'), {SpeechPart.verb});
      expect(service.partsOfSpeech('baked'), {SpeechPart.verb});
      expect(service.partsOfSpeech('loading'), {SpeechPart.noun, SpeechPart.verb});
      expect(service.partsOfSpeech('taller'), {SpeechPart.adjectiveSatellite});
    });

    test('is empty for unknown words', () {
      final service = makeService();
      addTearDown(service.close);
      expect(service.partsOfSpeech('xyzzy'), isEmpty);
    });

    test('matches the parts of the concepts lookup() returns', () {
      final service = makeService();
      addTearDown(service.close);
      for (final word in ['run', 'ran', 'users', 'boxes', 'fast', 'faster', 'loading', 'seed']) {
        final fromConcepts = service.lookup(word).concepts.map((c) => c.part).toSet();
        expect(service.partsOfSpeech(word), fromConcepts, reason: word);
      }
    });
  });

  // ---------------------------------------------------------------------------
  // lite edition: word classes and morphology without concepts
  // ---------------------------------------------------------------------------
  group('lite edition', () {
    late LexicorService lite;
    late LexicorService standard;
    setUp(() {
      lite = makeService(lite: true);
      standard = makeService();
    });
    tearDown(() {
      lite.close();
      standard.close();
    });

    test('has no concepts, relations, definitions or examples', () {
      expect(lite.hasConcepts, isFalse);
      expect(lite.hasRelations, isFalse);
      expect(lite.hasDefinitions, isFalse);
      expect(lite.hasExamples, isFalse);
      expect(standard.hasConcepts, isTrue);
    });

    test('gives the same parts of speech and lemmas as the full schema', () {
      for (final word in ['run', 'ran', 'users', 'boxes', 'flies', 'faster', 'loading', 'seed']) {
        expect(lite.partsOfSpeech(word), standard.partsOfSpeech(word), reason: word);
        for (final pos in SpeechPart.values) {
          expect(lite.lemmatize(word, pos), standard.lemmatize(word, pos), reason: '$word $pos');
        }
      }
    });

    test('lookup throws a helpful UnsupportedError', () {
      expect(
        () => lite.lookup('run'),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('lexicor_essential'),
          ),
        ),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // lemmatize
  // ---------------------------------------------------------------------------
  group('lemmatize', () {
    late LexicorService service;
    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('returns base form for known inflection', () {
      expect(service.lemmatize('ran', SpeechPart.verb), 'run');
    });

    test('returns original word when no mapping exists', () {
      expect(service.lemmatize('run', SpeechPart.verb), 'run');
      expect(service.lemmatize('xyzzies', SpeechPart.noun), 'xyzzies');
    });

    test('applies suffix rules for regular inflections', () {
      expect(service.lemmatize('users', SpeechPart.noun), 'user');
      expect(service.lemmatize('boxes', SpeechPart.noun), 'box');
      expect(service.lemmatize('baked', SpeechPart.verb), 'bake');
      expect(service.lemmatize('baking', SpeechPart.verb), 'bake');
      expect(service.lemmatize('flies', SpeechPart.verb), 'fly');
      expect(service.lemmatize('loading', SpeechPart.verb), 'load');
      expect(service.lemmatize('faster', SpeechPart.adjective), 'fast');
      expect(service.lemmatize('taller', SpeechPart.adjectiveSatellite), 'tall');
    });

    test('rules are POS-specific', () {
      // 'users' has no verb 'user', so it stays unchanged as a verb.
      expect(service.lemmatize('users', SpeechPart.verb), 'users');
    });

    test('keeps a word that is already a lemma of that POS', () {
      expect(service.lemmatize('seed', SpeechPart.verb), 'seed');
      expect(service.lemmatize('loading', SpeechPart.noun), 'loading');
    });

    test('irregular exceptions take precedence over rules', () {
      expect(service.lemmatize('ran', SpeechPart.verb), 'run');
    });
  });

  // ---------------------------------------------------------------------------
  // Invalid concept guard
  // ---------------------------------------------------------------------------
  group('invalid concept', () {
    late LexicorService service;

    setUp(() => service = makeService());
    tearDown(() => service.close());

    test('getRelated throws for non-ConceptImpl', () {
      expect(() => service.getRelated(_FakeConcept()), throwsArgumentError);
    });
  });
}

/// A stub [Concept] that is NOT a [ConceptImpl], used to test the guard clause.
class _FakeConcept implements Concept {
  @override
  SpeechPart get part => SpeechPart.noun;
  @override
  DomainCategory get category => DomainCategory.nounTops;
  @override
  String? get definition => null;
}
