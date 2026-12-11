import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/planning/cooked_batch.dart';

/// Review N12. The acceptance list the review names is covered here and in
/// `cooked_batch_log_test`: a scaled recipe, a later different batch weight,
/// frozen corrections, two people's independent portions, and partial
/// nutrition.
void main() {
  group('the share of the pot', () {
    test('320 g of a 1,600 g batch is a fifth', () {
      final CookedBatch? batch = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 320,
        batchServings: 4,
      );

      expect(batch!.fractionOfBatch, closeTo(0.2, 1e-9));
      expect(
        batch.servings,
        closeTo(0.8, 1e-9),
        reason: 'A fifth of a four-serving pot.',
      );
    });

    test('scales against the yield the recipe had at log time', () {
      // The same pot and the same plateful, logged from a recipe scaled to
      // six servings rather than four.
      final CookedBatch? batch = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 320,
        batchServings: 6,
      );

      expect(batch!.fractionOfBatch, closeTo(0.2, 1e-9));
      expect(
        batch.servings,
        closeTo(1.2, 1e-9),
        reason: 'A fifth of a six-serving pot is more servings, not more food.',
      );
    });

    test('two batches of one recipe may weigh different amounts', () {
      final CookedBatch wetter = CookedBatch.tryFrom(
        batchGrams: 1800,
        eatenGrams: 320,
        batchServings: 4,
      )!;
      final CookedBatch drier = CookedBatch.tryFrom(
        batchGrams: 1400,
        eatenGrams: 320,
        batchServings: 4,
      )!;

      expect(wetter.servings, lessThan(drier.servings));
      expect(
        wetter.batchGrams,
        isNot(drier.batchGrams),
        reason: 'The yield belongs to the batch, not to the recipe.',
      );
    });

    test('two people take independent shares of one pot', () {
      final CookedBatch mine = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 320,
        batchServings: 4,
      )!;
      final CookedBatch theirs = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 480,
        batchServings: 4,
      )!;

      expect(mine.servings, closeTo(0.8, 1e-9));
      expect(theirs.servings, closeTo(1.2, 1e-9));
      expect(
        mine.servings + theirs.servings,
        closeTo(2.0, 1e-9),
        reason: 'Half the pot between them, and neither had to divide it.',
      );
    });

    test('eating more than the measured pot is recorded, not clamped', () {
      // The pot was weighed before a top-up. Honest beats tidy.
      final CookedBatch batch = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 1700,
        batchServings: 4,
      )!;

      expect(batch.fractionOfBatch, greaterThan(1));
      expect(batch.servings, closeTo(4.25, 1e-9));
    });
  });

  group('a number that cannot describe a pot is refused', () {
    test('rather than throwing on the logging path', () {
      // Returning null stops the basis being recorded; it must not stop the
      // meal being logged.
      expect(
        CookedBatch.tryFrom(batchGrams: 0, eatenGrams: 320, batchServings: 4),
        isNull,
      );
      expect(
        CookedBatch.tryFrom(batchGrams: 1600, eatenGrams: -1, batchServings: 4),
        isNull,
      );
      expect(
        CookedBatch.tryFrom(
          batchGrams: 1600,
          eatenGrams: 320,
          batchServings: 0,
        ),
        isNull,
      );
    });

    test(
      'including NaN and Infinity, which tryParse hands back as doubles',
      () {
        // The hole the macro target validator had: `double.tryParse('NaN')`
        // returns a double, not null.
        for (final double bad in <double>[
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          expect(
            CookedBatch.tryFrom(
              batchGrams: bad,
              eatenGrams: 320,
              batchServings: 4,
            ),
            isNull,
            reason: '$bad is not a weight.',
          );
          expect(
            CookedBatch.tryFrom(
              batchGrams: 1600,
              eatenGrams: bad,
              batchServings: 4,
            ),
            isNull,
          );
        }
      },
    );
  });

  group('the record survives storage unchanged', () {
    test('a round trip returns the same basis', () {
      final CookedBatch batch = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 320,
        batchServings: 4,
      )!;

      expect(CookedBatch.fromJson(batch.toJson()), batch);
    });

    test(
      'absent or malformed reads as no weighed pot, never an invented one',
      () {
        // The reasoning the snapshot mapper gives for `coverage`: a meal frozen
        // before this existed was not logged by weight, and giving it a pot
        // would be a claim about history nobody made.
        expect(CookedBatch.fromJson(null), isNull);
        expect(CookedBatch.fromJson('1600 g'), isNull);
        expect(CookedBatch.fromJson(<String, Object?>{}), isNull);
        expect(
          CookedBatch.fromJson(<String, Object?>{
            'batch_grams': 1600,
            'eaten_grams': 320,
          }),
          isNull,
          reason: 'Without the yield there is nothing to scale against.',
        );
        expect(
          CookedBatch.fromJson(<String, Object?>{
            'batch_grams': 'heavy',
            'eaten_grams': 320,
            'batch_servings': 4,
          }),
          isNull,
        );
      },
    );
  });

  group('a corrected portion invalidates the basis', () {
    test('matchesServings agrees with the count it produced', () {
      final CookedBatch batch = CookedBatch.tryFrom(
        batchGrams: 1600,
        eatenGrams: 320,
        batchServings: 4,
      )!;

      expect(batch.matchesServings(0.8), isTrue);
      expect(
        batch.matchesServings(2),
        isFalse,
        reason:
            'Somebody corrected the portion; the pot no longer explains it.',
      );
    });
  });
}
