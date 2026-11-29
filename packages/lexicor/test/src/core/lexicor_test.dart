import 'dart:io';

import 'package:lexicor/lexicor.dart';
import 'package:test/test.dart';

/// Integration tests against the real edition databases.
///
/// Tests skip (and say so) when a database hasn't been built yet: run
/// `melos run build` from the workspace root. Editions are found through the
/// workspace's package config, the same way an app that depends on an edition
/// package finds it. All four are visible here, so auto-detection picks
/// complete.
void main() {
  // Paths are relative to packages/lexicor, where `dart test` runs.
  const databases = {
    DictionaryEdition.lite: '../lexicor_lite/lib/assets/lite.sqlite',
    DictionaryEdition.essential: '../lexicor_essential/lib/assets/essential.sqlite',
    DictionaryEdition.standard: '../lexicor_standard/lib/assets/standard.sqlite',
    DictionaryEdition.complete: '../lexicor_complete/lib/assets/complete.sqlite',
  };

  /// Returns false (and marks the test skipped) when [edition] isn't built.
  bool built(DictionaryEdition edition) {
    if (File(databases[edition]!).existsSync()) return true;
    markTestSkipped('${databases[edition]} not found — run `melos run build:${edition.name}`.');
    return false;
  }

  // ---------------------------------------------------------------------------
  // Opening
  // ---------------------------------------------------------------------------
  group('opening', () {
    test('without an edition opens the richest installed one', () async {
      if (!built(DictionaryEdition.complete)) return;
      final lexicor = await Lexicor.init();
      addTearDown(lexicor.close);
      expect(lexicor.edition, DictionaryEdition.complete);
      expect(lexicor.dataSource, startsWith('oewn'));
    });

    test('every edition opens by name, on disk, in memory and synchronously', () async {
      for (final edition in DictionaryEdition.values) {
        if (!built(edition)) return;
        for (final mode in StorageMode.values) {
          final lexicor = await Lexicor.init(edition: edition, mode: mode);
          expect(lexicor.edition, edition, reason: '$edition $mode');
          lexicor.close();
        }
        final sync = Lexicor.openSync(edition: edition);
        expect(sync.edition, edition);
        sync.close();
      }
    });

    test('customPath detects the edition from the file itself', () async {
      if (!built(DictionaryEdition.standard)) return;
      final lexicor = await Lexicor.init(customPath: databases[DictionaryEdition.standard]);
      addTearDown(lexicor.close);
      expect(lexicor.edition, DictionaryEdition.standard);
      expect(lexicor.hasRelations, isTrue);
    });

    test('feature flags follow the edition', () {
      const expected = {
        // edition: (concepts, relations, definitions, examples)
        DictionaryEdition.lite: (false, false, false, false),
        DictionaryEdition.essential: (true, false, false, false),
        DictionaryEdition.standard: (true, true, true, true),
        DictionaryEdition.complete: (true, true, true, true),
      };
      for (final MapEntry(key: edition, value: flags) in expected.entries) {
        if (!built(edition)) return;
        final lexicor = Lexicor.openSync(edition: edition);
        expect(
          (lexicor.hasConcepts, lexicor.hasRelations, lexicor.hasDefinitions, lexicor.hasExamples),
          flags,
          reason: '$edition',
        );
        lexicor.close();
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Lite edition
  // ---------------------------------------------------------------------------
  group('lite edition', () {
    test('classifies words and resolves morphology', () {
      if (!built(DictionaryEdition.lite)) return;
      final lexicor = Lexicor.openSync(edition: DictionaryEdition.lite);
      addTearDown(lexicor.close);

      expect(lexicor.partsOfSpeech('users'), contains(SpeechPart.noun));
      expect(lexicor.partsOfSpeech('fetches'), contains(SpeechPart.verb));
      expect(lexicor.partsOfSpeech('quickly'), {SpeechPart.adverb});
      expect(lexicor.lemmatize('ran', SpeechPart.verb), 'run');
      expect(lexicor.lemmatize('better', SpeechPart.adjective), 'good');
    });

    test('lookup is unavailable and says what to add instead', () {
      if (!built(DictionaryEdition.lite)) return;
      final lexicor = Lexicor.openSync(edition: DictionaryEdition.lite);
      addTearDown(lexicor.close);
      expect(() => lexicor.lookup('run'), throwsUnsupportedError);
    });

    test('agrees with the essential edition on word classes and lemmas', () {
      if (!built(DictionaryEdition.lite) || !built(DictionaryEdition.essential)) return;
      final lite = Lexicor.openSync(edition: DictionaryEdition.lite);
      final essential = Lexicor.openSync(edition: DictionaryEdition.essential);
      addTearDown(lite.close);
      addTearDown(essential.close);

      const words = [
        'run',
        'ran',
        'running',
        'users',
        'repositories',
        'fetches',
        'fetched',
        'loading',
        'better',
        'faster',
        'happiest',
        'went',
        'mapping',
        'seed',
        'bed',
        'glasses',
        'news',
        'quickly',
        'invoice',
        'warehouses',
        'large language model',
        'paris',
        'xyzzy',
      ];
      for (final word in words) {
        expect(lite.partsOfSpeech(word), essential.partsOfSpeech(word), reason: word);
        for (final pos in SpeechPart.values) {
          expect(lite.lemmatize(word, pos), essential.lemmatize(word, pos), reason: '$word $pos');
        }
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Essential edition
  // ---------------------------------------------------------------------------
  group('essential edition', () {
    test('looks up concepts and synonyms', () async {
      if (!built(DictionaryEdition.essential)) return;
      final lexicor = await Lexicor.init(edition: DictionaryEdition.essential);
      addTearDown(lexicor.close);

      expect(lexicor.lookup('users').resolvedForms, ['users', 'user']);
      expect(lexicor.synonyms(lexicor.lookup('car').primary!), contains('automobile'));
    });

    test("every concept's category is listed by DomainCategory.forPart", () async {
      if (!built(DictionaryEdition.essential)) return;
      final lexicor = await Lexicor.init(edition: DictionaryEdition.essential);
      addTearDown(lexicor.close);

      // 'big' and 'tall' are adjective satellites, which use adj.all.
      for (final word in ['bank', 'run', 'big', 'tall', 'quickly', 'happy', 'dog', 'eat']) {
        for (final concept in lexicor.lookup(word).concepts) {
          expect(
            DomainCategory.forPart(concept.part),
            contains(concept.category),
            reason: '$word: ${concept.part} / ${concept.category}',
          );
        }
      }
    });

    test('has no relations, definitions or examples', () async {
      if (!built(DictionaryEdition.essential)) return;
      final lexicor = await Lexicor.init(edition: DictionaryEdition.essential);
      addTearDown(lexicor.close);

      final dog = lexicor.lookup('dog').primary!;
      expect(dog.definition, isNull);
      expect(lexicor.related(dog).isEmpty, isTrue);
      expect(lexicor.traverse(dog, RelationType.hypernym), isEmpty);
      expect(lexicor.examples(dog), isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // Standard edition
  // ---------------------------------------------------------------------------
  group('standard edition', () {
    test('populates definitions and walks the hypernym chain', () async {
      if (!built(DictionaryEdition.standard)) return;
      final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);
      addTearDown(lexicor.close);

      final dog = lexicor.lookup('dog').primary!;
      expect(dog.definition, isNotEmpty);
      final chain = lexicor.traverse(dog, RelationType.hypernym, maxDepth: 3);
      expect(chain.map((r) => r.word), contains('canine'));
      expect(chain.first.depth, 1);
    });

    test('returns usage examples, including ones sharing an upstream id', () {
      if (!built(DictionaryEdition.standard)) return;
      final lexicor = Lexicor.openSync(edition: DictionaryEdition.standard);
      addTearDown(lexicor.close);

      // OEWN gives both of these examples sample id 1; 0.2.0 kept only one.
      final able = lexicor.lookup('able').concepts;
      final abash = lexicor.lookup('abash').concepts;
      expect(able.expand(lexicor.examples), contains('able to swim'));
      expect(abash.expand(lexicor.examples), contains('The bad news will abash him'));
    });

    test('keeps named entities and instance relations', () async {
      if (!built(DictionaryEdition.standard)) return;
      final lexicor = await Lexicor.init(edition: DictionaryEdition.standard);
      addTearDown(lexicor.close);

      final paris = lexicor.lookup('paris').primary!;
      expect(
        lexicor.related(paris, type: RelationType.instanceHypernym).words(),
        contains('national capital'),
      );
    });
  });
}
