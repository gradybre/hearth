/// Checking what a model sent back, before any of it reaches a weight.
///
/// The packet's sharpest rule lives here: a model-supplied citation cannot
/// establish verification. Several of these tests exist only to prove that a
/// confident-looking reference buys a reply nothing at all.
library;

import 'package:hearth/domain/measurement/ai_measure_proposal.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:test/test.dart';

/// The two iceberg rows, as the real library holds them.
PortionMeasure _row(String form, double grams) => PortionMeasure(
  portion: Quantity.of(1, Units.cup),
  grams: grams,
  preparation: form,
  source: const MeasureSource(
    kind: MeasureSourceKind.usda,
    locator: 'fdc:169248',
    version: 'SR28',
  ),
);

AiMeasureRequest _asking({
  Quantity? quantity,
  List<PortionMeasure>? candidates,
}) => AiMeasureRequest(
  ingredientText: '2 cups lettuce, chopped or torn',
  quantity: quantity ?? Quantity.of(2, Units.cup),
  foodName: 'Lettuce, iceberg, raw',
  candidates:
      candidates ?? <PortionMeasure>[_row('chopped', 57), _row('shredded', 72)],
);

void main() {
  group('choosing one of the records we sent', () {
    test('takes the grams from the record, not from the reply', () {
      final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
        <String, Object?>{
          'candidate_locator': 'fdc:169248',
          'candidate_preparation': 'chopped',
          // The model's own arithmetic, deliberately wrong and deliberately
          // ignored. A disagreement here could only ever be settled in the
          // record's favour, so it is not even consulted.
          'estimate_grams': 999,
        },
        against: _asking(),
      );

      expect(p, isA<AiChoseCandidate>());
      expect((p! as AiChoseCandidate).measure.grams, 57);
      // Not an estimate: the model contributed a choice, not a number.
      expect((p as AiChoseCandidate).measure.isEstimate, isFalse);
    });

    test('the form has to match too, not just the food', () {
      // A locator alone would let "chopped" be answered with the shredded row
      // of the same record — 144 g where 114 g was right. That confusion is
      // the entire reason this feature exists.
      final (
        AiMeasureProposal? p,
        AiMeasureRejection? why,
      ) = AiMeasureValidator.validate(<String, Object?>{
        'candidate_locator': 'fdc:169248',
        'candidate_preparation': 'julienned',
      }, against: _asking());

      expect(p, isNull);
      expect(why, AiMeasureRejection.unknownCandidate);
    });

    test('a record we never sent is refused outright', () {
      final (
        AiMeasureProposal? p,
        AiMeasureRejection? why,
      ) = AiMeasureValidator.validate(<String, Object?>{
        'candidate_locator': 'fdc:99999',
      }, against: _asking());

      expect(p, isNull);
      expect(why, AiMeasureRejection.unknownCandidate);
    });
  });

  group('a citation establishes nothing', () {
    test('a reference with no candidate is an estimate at best', () {
      final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
        <String, Object?>{
          'estimate_grams': 110,
          // Plausible, specific, and worth exactly nothing: no candidate was
          // named, so nothing here is checkable.
          'source': 'USDA SR28, NDB 11252',
          'citation': 'FoodData Central, cup chopped = 57 g',
          'verified': true,
        },
        against: _asking(),
      );

      expect(p, isA<AiEstimated>());
      final PortionMeasure m = (p! as AiEstimated).asMeasure(
        Quantity.of(2, Units.cup),
      );
      expect(m.isEstimate, isTrue);
      expect(m.source.kind, MeasureSourceKind.aiEstimate);
      // The footnote does not travel. Nothing reads it, so nothing can be
      // misled by it later.
      expect(m.source.locator, isNull);
    });

    test('and `verified: true` does not make an unknown record known', () {
      final (
        AiMeasureProposal? p,
        AiMeasureRejection? why,
      ) = AiMeasureValidator.validate(<String, Object?>{
        'candidate_locator': 'fdc:00000',
        'verified': true,
        'source': 'USDA',
      }, against: _asking());

      expect(p, isNull);
      expect(why, AiMeasureRejection.unknownCandidate);
    });
  });

  group('an estimate of its own', () {
    test('a plausible weight is accepted and labelled', () {
      final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
        <String, Object?>{
          'estimate_grams': 110,
          'assumptions': <String>['Assumed loosely packed', 'Raw'],
        },
        against: _asking(),
      );

      expect((p! as AiEstimated).grams, 110);
      expect((p as AiEstimated).assumptions, <String>[
        'Assumed loosely packed',
        'Raw',
      ]);
    });

    test('a weight wrong by a factor is refused', () {
      // 2 cups is about 473 ml. Five kilograms of lettuce in it is not an
      // unusual ingredient, it is a misplaced decimal.
      final (
        AiMeasureProposal? p,
        AiMeasureRejection? why,
      ) = AiMeasureValidator.validate(<String, Object?>{
        'estimate_grams': 5000,
      }, against: _asking());

      expect(p, isNull);
      expect(why, AiMeasureRejection.implausibleDensity);
    });

    test('nothing usable as a number is refused, not coerced', () {
      for (final Object? bad in <Object?>[
        0,
        -5,
        'about a cup',
        null,
        double.nan,
      ]) {
        final (
          AiMeasureProposal? p,
          AiMeasureRejection? why,
        ) = AiMeasureValidator.validate(<String, Object?>{
          'estimate_grams': bad,
        }, against: _asking());
        expect(p, isNull, reason: 'accepted $bad');
        expect(why, isNotNull);
      }
    });

    test('a mass line is not density-checked, having no volume', () {
      final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
        <String, Object?>{'estimate_grams': 120},
        against: _asking(quantity: Quantity.of(4, Units.ounce)),
      );

      expect(p, isA<AiEstimated>());
    });
  });

  test('"I do not know" is a permitted answer', () {
    final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
      <String, Object?>{'insufficient': true, 'note': 'No form given'},
      against: _asking(),
    );

    expect(p, isA<AiInsufficient>());
    expect((p! as AiInsufficient).note, 'No form given');
  });

  group('what comes back is bounded', () {
    test('at most three assumptions, however many arrive', () {
      final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
        <String, Object?>{
          'estimate_grams': 110,
          'assumptions': <String>['a', 'b', 'c', 'd', 'e'],
        },
        against: _asking(),
      );

      expect((p! as AiEstimated).assumptions, hasLength(3));
    });

    test('and each one is truncated, because this is rendered', () {
      final (AiMeasureProposal? p, _) = AiMeasureValidator.validate(
        <String, Object?>{
          'estimate_grams': 110,
          'assumptions': <String>['x' * 500],
        },
        against: _asking(),
      );

      expect(
        (p! as AiEstimated).assumptions.single.length,
        lessThanOrEqualTo(120),
      );
    });

    test('a reply that is not an object at all is refused', () {
      for (final Object? bad in <Object?>[
        'yes',
        42,
        null,
        <String>['a'],
      ]) {
        final (AiMeasureProposal? p, AiMeasureRejection? why) =
            AiMeasureValidator.validate(bad, against: _asking());
        expect(p, isNull);
        expect(why, AiMeasureRejection.notAnObject);
      }
    });

    test('an empty reply answers nothing rather than guessing zero', () {
      final (AiMeasureProposal? p, AiMeasureRejection? why) =
          AiMeasureValidator.validate(<String, Object?>{}, against: _asking());

      expect(p, isNull);
      expect(why, AiMeasureRejection.noAnswer);
    });
  });
}
