import 'package:lexicor/lexicor.dart';
import 'package:test/test.dart';

void main() {
  group('DomainCategory.forPart', () {
    test('groups the 45 categories by part of speech', () {
      expect(DomainCategory.forPart(SpeechPart.noun), hasLength(26));
      expect(DomainCategory.forPart(SpeechPart.verb), hasLength(15));
      expect(DomainCategory.forPart(SpeechPart.adjective), hasLength(3));
      expect(DomainCategory.forPart(SpeechPart.adverb), [DomainCategory.advAll]);
    });

    test('gives adjective satellites the adjective categories', () {
      expect(
        DomainCategory.forPart(SpeechPart.adjectiveSatellite),
        DomainCategory.forPart(SpeechPart.adjective),
      );
      expect(
        DomainCategory.forPart(SpeechPart.adjectiveSatellite),
        contains(DomainCategory.adjAll),
      );
    });

    test('covers every category exactly once across the main parts of speech', () {
      final all = [
        for (final part in [
          SpeechPart.noun,
          SpeechPart.verb,
          SpeechPart.adjective,
          SpeechPart.adverb,
        ])
          ...DomainCategory.forPart(part),
      ];
      expect(all.toSet(), DomainCategory.values.toSet());
      expect(all, hasLength(DomainCategory.values.length));
    });

    test('every listed category reports that part', () {
      for (final part in SpeechPart.values) {
        final expected = part == SpeechPart.adjectiveSatellite ? SpeechPart.adjective : part;
        for (final category in DomainCategory.forPart(part)) {
          expect(category.part, expected, reason: '$category');
        }
      }
    });

    test('returns an unmodifiable list', () {
      expect(
        () => DomainCategory.forPart(SpeechPart.noun).add(DomainCategory.advAll),
        throwsUnsupportedError,
      );
    });
  });

  test('toString names the part', () {
    expect(DomainCategory.nounFood.toString(), 'DomainCategory(label: noun.food, part: noun)');
  });
}
