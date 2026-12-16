/// The seven-line salad from the reported recipe, end to end through the
/// shared resolver.
///
/// Four of these lines came back as a silent nothing in the shipped app: the
/// screenshot shows "no serving in tbsp. Tap to fix." three times and a
/// lettuce link whose calculation nobody could see. The arithmetic asserted
/// here is the acceptance packet's, to the last digit.
///
/// The nutrient vectors are synthetic test doubles chosen to isolate portion
/// maths. They are not anybody's real nutrition and must never be loaded into
/// a food library.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/measurement/measurement_choice.dart';
import 'package:hearth/domain/measurement/measurement_macros.dart';
import 'package:hearth/domain/measurement/measurement_resolution.dart';
import 'package:hearth/domain/measurement/measurement_resolver.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

Macros vector(double kcal, double protein, double carb, double fat) =>
    Macros(kcal: kcal, proteinG: protein, carbG: carb, fatG: fat);

Food foodWith({
  required String id,
  required String name,
  required num amount,
  required Unit unit,
  required Macros macros,
  bool isReference = false,
}) => Food(
  id: id,
  name: name,
  source: FoodSource.usda,
  servingOptions: <ServingOption>[
    ServingOption(
      id: '$id-serving',
      label: '$amount ${unit.label}',
      amount: Quantity.of(amount, unit),
      macros: macros,
      isReference: isReference,
    ),
  ],
);

PortionMeasure reference({
  required num portion,
  required Unit unit,
  required double grams,
  required String preparation,
  required String ndb,
  EdibleBasis basis = EdibleBasis.unspecified,
}) => PortionMeasure(
  portion: Quantity.of(portion, unit),
  grams: grams,
  preparation: preparation,
  basis: basis,
  // Mirrors the library: a published generic reference applied to whatever
  // food the cook matched is a borrow, and reads as an estimate.
  isApproximate: true,
  source: MeasureSource(
    kind: MeasureSourceKind.curated,
    locator: 'ndb:$ndb',
    version: 'SR28',
    displayName: 'USDA SR28',
  ),
);

// ---------------------------------------------------------------------------
// The seven foods, as the acceptance fixture specifies them.
// ---------------------------------------------------------------------------

final Food lettuce = foodWith(
  id: 'lettuce',
  name: 'Lettuce, iceberg, raw',
  amount: 100,
  unit: Units.gram,
  macros: vector(17, 1, 3, 0.1),
  isReference: true,
);

final Food chicken = foodWith(
  id: 'chicken',
  name: 'Cooked chicken breast',
  amount: 100,
  unit: Units.gram,
  macros: vector(165, 31, 0, 3.6),
  isReference: true,
);

final Food cheddar = foodWith(
  id: 'cheddar',
  name: 'Shredded Sharp Cheddar Cheese',
  amount: 0.25,
  unit: Units.cup,
  macros: vector(110, 7, 1, 9),
);

final Food raisins = foodWith(
  id: 'raisins',
  name: 'Raisins',
  amount: 100,
  unit: Units.gram,
  macros: vector(300, 3, 79, 0.5),
  isReference: true,
);

final Food bacon = foodWith(
  id: 'bacon',
  name: 'bacon bits',
  amount: 1,
  unit: Units.tbsp,
  macros: vector(25, 3, 0.5, 1.5),
);

final Food sunflower = foodWith(
  id: 'sunflower',
  name: 'Seeds, sunflower seed kernels, dried',
  amount: 100,
  unit: Units.gram,
  macros: vector(584, 21, 20, 51),
  isReference: true,
);

final Food balsamic = foodWith(
  id: 'balsamic',
  name: 'Vinegar, balsamic',
  amount: 100,
  unit: Units.gram,
  macros: vector(88, 0.5, 17, 0),
  isReference: true,
);

final PortionMeasure icebergChopped = reference(
  portion: 1,
  unit: Units.cup,
  grams: 57,
  preparation: 'chopped',
  ndb: '11252',
);

final PortionMeasure icebergShredded = reference(
  portion: 1,
  unit: Units.cup,
  grams: 72,
  preparation: 'shredded',
  ndb: '11252',
);

final PortionMeasure raisinsLoose = reference(
  portion: 1,
  unit: Units.cup,
  grams: 145,
  preparation: 'seedless, not packed',
  basis: EdibleBasis.loose,
  ndb: '09298',
);

final PortionMeasure sunflowerKernels = reference(
  portion: 1,
  unit: Units.cup,
  grams: 140,
  preparation: 'dried kernels without hulls',
  basis: EdibleBasis.shelled,
  ndb: '12036',
);

final PortionMeasure balsamicTbsp = reference(
  portion: 1,
  unit: Units.tbsp,
  grams: 16,
  preparation: 'plain balsamic',
  ndb: '02069',
);

/// One line of the salad.
class Line {
  const Line({
    required this.id,
    required this.amount,
    required this.unit,
    required this.food,
    this.preparation,
    this.measures = const <PortionMeasure>[],
  });

  final String id;
  final num amount;
  final Unit unit;
  final Food food;
  final String? preparation;
  final List<PortionMeasure> measures;

  MeasurementResolution resolve({MeasurementChoice? reviewed}) =>
      MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(amount, unit),
          food: food,
          preparation: preparation,
          reviewed: reviewed,
          measures: measures,
        ),
      );
}

List<Line> salad({double scale = 1}) => <Line>[
  Line(
    id: 'lettuce',
    amount: 2 * scale,
    unit: Units.cup,
    food: lettuce,
    preparation: 'chopped or torn',
    measures: <PortionMeasure>[icebergChopped, icebergShredded],
  ),
  Line(
    id: 'chicken',
    amount: 3 * scale,
    unit: Units.ounce,
    food: chicken,
    preparation: 'diced or sliced',
  ),
  Line(id: 'cheddar', amount: 0.25 * scale, unit: Units.cup, food: cheddar),
  Line(
    id: 'raisins',
    amount: 2 * scale,
    unit: Units.tbsp,
    food: raisins,
    measures: <PortionMeasure>[raisinsLoose],
  ),
  Line(id: 'bacon', amount: 1 * scale, unit: Units.tbsp, food: bacon),
  Line(
    id: 'sunflower',
    amount: 1 * scale,
    unit: Units.tbsp,
    food: sunflower,
    measures: <PortionMeasure>[sunflowerKernels],
  ),
  Line(
    id: 'balsamic',
    amount: 2 * scale,
    unit: Units.tbsp,
    food: balsamic,
    measures: <PortionMeasure>[balsamicTbsp],
  ),
];

/// The reviewed lettuce decision: the cook chose chopped.
MeasurementChoice choseChopped(PortionMeasure form) => MeasurementChoice(
  ingredientId: 'lettuce',
  foodId: 'lettuce',
  measure: form,
  againstPreparation: 'chopped or torn',
  reviewedAt: DateTime.utc(2026, 12, 15),
);

void expectClose(double actual, double expected) =>
    expect(actual, closeTo(expected, 1e-9));

void main() {
  group('the salad before anybody reviews it', () {
    test('only the lettuce line asks a question', () {
      final Map<String, MeasurementOutcome> outcomes =
          <String, MeasurementOutcome>{
            for (final Line line in salad()) line.id: line.resolve().outcome,
          };

      expect(outcomes, <String, MeasurementOutcome>{
        'lettuce': MeasurementOutcome.needsPreparationChoice,
        'chicken': MeasurementOutcome.resolved,
        'cheddar': MeasurementOutcome.resolved,
        'raisins': MeasurementOutcome.resolved,
        'bacon': MeasurementOutcome.resolved,
        'sunflower': MeasurementOutcome.resolved,
        'balsamic': MeasurementOutcome.resolved,
      });
    });

    test('the question offers both cuts and neither is picked for you', () {
      final MeasurementResolution lettuceLine = salad().first.resolve();

      expect(lettuceLine.candidates, hasLength(2));
      expect(
        lettuceLine.candidates.map((PortionMeasure m) => m.preparation),
        containsAll(<String>['chopped', 'shredded']),
      );
      expect(lettuceLine.grams, isNull);
      expect(lettuceLine.needsReview, isTrue);
    });

    test('three ounces of chicken needs no evidence and no review', () {
      // Mass against a per-100 g record is arithmetic. The line's "diced or
      // sliced" is a note to the cook and must not turn into a question.
      final MeasurementResolution line = salad()[1].resolve();

      expect(line.reason, MeasurementReason.sameKindServing);
      expectClose(line.servingCount!, 0.85048569375);
      expect(line.isEstimate, isFalse);
    });

    test('a quarter cup of cheddar is one serving, not a weight', () {
      final MeasurementResolution line = salad()[2].resolve();

      expect(line.reason, MeasurementReason.directServing);
      expect(line.servingCount, 1);
      expect(line.grams, isNull, reason: 'no gram conversion was needed');
    });

    test('a tablespoon of bacon bits borrows no density', () {
      final MeasurementResolution line = salad()[4].resolve();

      expect(line.reason, MeasurementReason.directServing);
      expect(line.servingCount, 1);
      expect(line.grams, isNull);
    });

    test('the three broken tablespoon lines now carry a weight', () {
      // These are the three "no serving in tbsp. Tap to fix." rows.
      expectClose(salad()[3].resolve().grams!, 18.125);
      expectClose(salad()[5].resolve().grams!, 8.75);
      expectClose(salad()[6].resolve().grams!, 32);
    });

    test('an unconfirmed form reads as an estimate, never as settled', () {
      for (final int index in <int>[3, 5, 6]) {
        expect(
          salad()[index].resolve().isEstimate,
          isTrue,
          reason: 'nobody has confirmed the form for ${salad()[index].id}',
        );
      }
    });
  });

  group('once the cook chooses a cut', () {
    test('chopped gives 114 g and 19.38 kcal', () {
      final MeasurementResolution line = salad().first.resolve(
        reviewed: choseChopped(icebergChopped),
      );

      expect(line.outcome, MeasurementOutcome.resolved);
      expectClose(line.grams!, 114);
      expectClose(MeasurementMacros.of(lettuce, line)!.kcal, 19.38);
      expect(line.reason, MeasurementReason.reviewedForThisLine);
    });

    test('shredded gives 144 g and 24.48 kcal', () {
      final MeasurementResolution line = salad().first.resolve(
        reviewed: choseChopped(icebergShredded),
      );

      expectClose(line.grams!, 144);
      expectClose(MeasurementMacros.of(lettuce, line)!.kcal, 24.48);
    });

    test('a reviewed reference is exact arithmetic and still an estimate', () {
      // "An approximate weight may be precise in the test arithmetic while
      // remaining an estimate in the UI." Confirming which cut was meant
      // settles the form; it does not turn a published generic figure into
      // a measurement of what is actually in this kitchen.
      final MeasurementResolution line = salad().first.resolve(
        reviewed: choseChopped(icebergChopped),
      );

      expectClose(line.grams!, 114);
      expect(line.isEstimate, isTrue);
    });

    test('a weight the cook actually measured is not an estimate', () {
      // Run D: the whole 2 cups weighed at 100 g.
      final MeasurementResolution line = salad().first.resolve(
        reviewed: MeasurementChoice(
          ingredientId: 'lettuce',
          foodId: 'lettuce',
          againstPreparation: 'chopped or torn',
          reviewedAt: DateTime.utc(2026, 12, 15),
          measure: PortionMeasure(
            portion: Quantity.of(2, Units.cup),
            grams: 100,
            preparation: 'chopped or torn',
            source: const MeasureSource(
              kind: MeasureSourceKind.recipeMeasured,
              displayName: 'Weighed at home',
            ),
          ),
        ),
      );

      expectClose(line.grams!, 100);
      expect(line.isEstimate, isFalse);
      expectClose(MeasurementMacros.of(lettuce, line)!.kcal, 17);
    });

    test('a measured 2 cups gives 50 g for 1 cup and 25 g for a half', () {
      // "For a weighed 2 cups totaling 100 g, store 50 g per cup for that
      // form." Scaling the reviewed ratio, never reusing the entered total.
      final PortionMeasure weighed = PortionMeasure(
        portion: Quantity.of(2, Units.cup),
        grams: 100,
        preparation: 'chopped or torn',
        source: const MeasureSource(kind: MeasureSourceKind.recipeMeasured),
      );

      expectClose(weighed.gramsFor(Quantity.of(1, Units.cup))!, 50);
      expectClose(weighed.gramsFor(Quantity.of(0.5, Units.cup))!, 25);
    });

    test('all seven resolve, with no AI anywhere in reach', () {
      final List<MeasurementResolution> resolved = <MeasurementResolution>[
        for (final Line line in salad())
          line.resolve(
            reviewed: line.id == 'lettuce'
                ? choseChopped(icebergChopped)
                : null,
          ),
      ];

      expect(resolved.every((MeasurementResolution r) => r.isResolved), isTrue);
      expect(
        resolved.any(
          (MeasurementResolution r) => r.reason == MeasurementReason.aiEstimate,
        ),
        isFalse,
      );
    });
  });

  group('the whole-dish arithmetic', () {
    Macros totalFor({double scale = 1}) {
      Macros total = Macros.zero;
      for (final Line line in salad(scale: scale)) {
        final MeasurementResolution resolution = line.resolve(
          reviewed: line.id == 'lettuce' ? choseChopped(icebergChopped) : null,
        );
        total = total + MeasurementMacros.of(line.food, resolution)!;
      }
      return total;
    }

    test('matches the packet vector to the last digit', () {
      final Macros total = totalFor();

      expectClose(total.kcal, 428.34513946875);
      expectClose(total.proteinG, 40.04630650625);
      expectClose(total.carbG, 26.42875);
      expectClose(total.fatG, 18.2288734975);
    });

    test('one test serving is exactly half the dish', () {
      final Macros total = totalFor();

      expectClose(total.kcal / 2, 214.172569734375);
      expectClose(total.proteinG / 2, 20.023153253125);
      expectClose(total.carbG / 2, 13.214375);
      expectClose(total.fatG / 2, 9.11443674875);
    });

    test('scaling the recipe 2x doubles every contribution exactly once', () {
      final Macros single = totalFor();
      final Macros doubled = totalFor(scale: 2);

      expectClose(doubled.kcal, single.kcal * 2);
      expectClose(doubled.proteinG, single.proteinG * 2);
      expectClose(doubled.carbG, single.carbG * 2);
      expectClose(doubled.fatG, single.fatG * 2);
    });

    test('scaling by a half halves it, with no premature rounding', () {
      final Macros single = totalFor();
      final Macros halved = totalFor(scale: 0.5);

      expectClose(halved.kcal, single.kcal / 2);
      expectClose(halved.fatG, single.fatG / 2);
    });
  });

  group('stability', () {
    test('reordering the available measures changes nothing', () {
      // "Reordering portions cannot change the selected calculation."
      final MeasurementResolution forwards = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.cup),
          food: lettuce,
          preparation: 'chopped',
          measures: <PortionMeasure>[icebergChopped, icebergShredded],
        ),
      );
      final MeasurementResolution backwards = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.cup),
          food: lettuce,
          preparation: 'chopped',
          measures: <PortionMeasure>[icebergShredded, icebergChopped],
        ),
      );

      expectClose(forwards.grams!, 114);
      expectClose(backwards.grams!, 114);
    });

    test('the offered cuts come back in the same order either way', () {
      List<String?> cutsFrom(List<PortionMeasure> measures) =>
          MeasurementResolver.resolve(
            MeasurementRequest(
              amount: Quantity.of(2, Units.cup),
              food: lettuce,
              preparation: 'chopped or torn',
              measures: measures,
            ),
          ).candidates.map((PortionMeasure m) => m.preparation).toList();

      expect(
        cutsFrom(<PortionMeasure>[icebergChopped, icebergShredded]),
        cutsFrom(<PortionMeasure>[icebergShredded, icebergChopped]),
      );
    });

    test('an unambiguous cut in the line prefills without asking', () {
      // "If the cook already supplied an unambiguous form and a suitable
      // reference exists, prefill during normal review."
      final MeasurementResolution line = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.cup),
          food: lettuce,
          preparation: 'shredded',
          measures: <PortionMeasure>[icebergChopped, icebergShredded],
        ),
      );

      expect(line.outcome, MeasurementOutcome.resolved);
      expectClose(line.grams!, 144);
    });
  });

  group('what it still refuses to do', () {
    test('torn leaves cannot quietly borrow the chopped figure', () {
      // Run C: "A torn-only line cannot silently use either."
      final MeasurementResolution line = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.cup),
          food: lettuce,
          preparation: 'torn',
          measures: <PortionMeasure>[icebergChopped, icebergShredded],
        ),
      );

      expect(line.outcome, MeasurementOutcome.needsPreparationChoice);
      expect(line.grams, isNull);
    });

    test('a stale decision for another food is ignored, not reused', () {
      final MeasurementResolution line = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.cup),
          food: lettuce,
          preparation: 'chopped or torn',
          measures: <PortionMeasure>[icebergChopped, icebergShredded],
          reviewed: MeasurementChoice(
            ingredientId: 'lettuce',
            foodId: 'romaine',
            measure: icebergChopped,
            againstPreparation: 'chopped or torn',
            reviewedAt: DateTime.utc(2026, 12, 15),
          ),
        ),
      );

      expect(line.outcome, MeasurementOutcome.needsPreparationChoice);
    });

    test('editing the wording reopens the question', () {
      final MeasurementResolution line = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.cup),
          food: lettuce,
          preparation: 'shredded',
          measures: <PortionMeasure>[icebergChopped],
          reviewed: choseChopped(icebergChopped),
        ),
      );

      // The decision was made against "chopped or torn"; the line now says
      // shredded, so the old answer must not travel with it.
      expect(line.reason, isNot(MeasurementReason.reviewedForThisLine));
    });

    test('a line with no food asks nothing and claims nothing', () {
      final MeasurementResolution line = MeasurementResolver.resolve(
        const MeasurementRequest(amount: null),
      );

      expect(line.outcome, MeasurementOutcome.noQuantity);
      expect(line.grams, isNull);
      expect(MeasurementMacros.of(lettuce, line), isNull);
    });

    test('an unresolved line yields no macros, which is not zero', () {
      final MeasurementResolution line = salad().first.resolve();

      expect(line.isResolved, isFalse);
      expect(
        MeasurementMacros.of(lettuce, line),
        isNull,
        reason: 'a gap must never add itself in as a confident zero',
      );
    });
  });

  group('evidence straight off the USDA record', () {
    // Both rows as FoodData Central actually states them for NDB 12036.
    final List<PortionMeasure> sunflowerFromUsda = <PortionMeasure>[
      PortionMeasure(
        portion: Quantity.of(1, Units.cup),
        grams: 140,
        source: const MeasureSource(
          kind: MeasureSourceKind.usda,
          locator: 'usda-sr-legacy:12036',
        ),
      ),
      PortionMeasure(
        portion: Quantity.of(1, Units.cup),
        grams: 46,
        preparation: 'with hulls, edible yield',
        basis: EdibleBasis.inShell,
        source: const MeasureSource(
          kind: MeasureSourceKind.usda,
          locator: 'usda-sr-legacy:12036',
        ),
      ),
    ];

    test(
      'the in-shell yield does not turn an answered line into a question',
      () {
        final MeasurementResolution line = MeasurementResolver.resolve(
          MeasurementRequest(
            amount: Quantity.of(1, Units.tbsp),
            food: sunflower,
            measures: sunflowerFromUsda,
          ),
        );

        expect(line.outcome, MeasurementOutcome.resolved);
        expectClose(line.grams!, 8.75);
      },
    );

    test('a cook who says in-shell gets the in-shell figure offered', () {
      final MeasurementResolution line = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(1, Units.cup),
          food: sunflower,
          preparation: 'in shell',
          measures: sunflowerFromUsda,
        ),
      );

      expect(
        line.outcome,
        MeasurementOutcome.needsPreparationChoice,
        reason: 'both rows are now plausible, so it is the cook\'s call',
      );
      expect(line.candidates, hasLength(2));
    });

    test('a tablespoon row beats a rounded cup row for a tablespoon line', () {
      // Balsamic states tbsp=16 g and cup=255 g. Off the cup row two
      // tablespoons is 31.875 g; the matching spoon measure gives 32 g.
      final MeasurementResolution line = MeasurementResolver.resolve(
        MeasurementRequest(
          amount: Quantity.of(2, Units.tbsp),
          food: balsamic,
          preparation: 'plain balsamic',
          measures: <PortionMeasure>[
            PortionMeasure(
              portion: Quantity.of(1, Units.cup),
              grams: 255,
              preparation: 'plain balsamic',
              source: const MeasureSource(
                kind: MeasureSourceKind.usda,
                locator: 'usda-sr-legacy:2069',
              ),
            ),
            PortionMeasure(
              portion: Quantity.of(1, Units.tbsp),
              grams: 16,
              preparation: 'plain balsamic',
              source: const MeasureSource(
                kind: MeasureSourceKind.usda,
                locator: 'usda-sr-legacy:2069',
              ),
            ),
          ],
        ),
      );

      expectClose(line.grams!, 32);
    });
  });
}
