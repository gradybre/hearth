/// Parsing real USDA FoodData Central portion rows.
///
/// Every row below is verbatim from the live SR Legacy record named above it,
/// fetched from FoodData Central while this was written. They are kept as
/// data rather than paraphrased, because the traps in this format are all in
/// the exact wording.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/parsing/usda_portion_parser.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

UsdaPortionRow row(num amount, String? modifier, num grams) => UsdaPortionRow(
  amount: amount,
  modifier: modifier,
  gramWeight: grams,
  // SR Legacy states this for almost every row: the real unit is in the
  // modifier text, and anything reading measureUnit gets nothing.
  measureUnitName: 'undetermined',
);

List<PortionMeasure> parse(List<UsdaPortionRow> rows, String ndb) =>
    UsdaPortionParser.measuresFrom(
      rows,
      locator: 'usda-sr-legacy:$ndb',
      version: 'SR Legacy 2019-04-01',
      displayName: 'USDA',
    );

/// Lettuce, iceberg (includes crisphead types), raw — fdcId 169248, NDB 11252.
final List<UsdaPortionRow> icebergRows = <UsdaPortionRow>[
  row(1, 'cup, chopped (1/2" pieces, loosely packed)', 57),
  row(1, 'head, large', 755),
  row(1, 'head, medium (6" dia)', 539),
  row(1, 'leaf, large', 15),
  row(1, 'cup shredded', 72),
  row(1, 'leaf, small', 5),
  row(1, 'head, small', 324),
  row(1, 'NLEA Serving', 89),
  row(1, 'leaf, medium', 8),
];

/// Seeds, sunflower seed kernels, dried — fdcId 170562, NDB 12036.
final List<UsdaPortionRow> sunflowerRows = <UsdaPortionRow>[
  row(1, 'cup', 140),
  row(1, 'cup, with hulls, edible yield', 46),
];

/// Vinegar, balsamic — fdcId 172241, NDB 2069.
final List<UsdaPortionRow> balsamicRows = <UsdaPortionRow>[
  row(1, 'tbsp', 16),
  row(1, 'tsp', 5.3),
  row(1, 'cup', 255),
];

/// Raisins, dark, seedless — fdcId 168165, NDB 9298.
final List<UsdaPortionRow> raisinRows = <UsdaPortionRow>[
  row(1, 'oz (60 raisins)', 28.35),
  row(1, 'miniature box (.5 oz)', 14),
  row(1, 'small box (1.5 oz)', 43),
  row(50, 'raisins', 26),
  row(1, 'cup (not packed)', 145),
  row(1, 'cup, packed', 165),
];

void main() {
  group('iceberg lettuce, nine portions of which two are volumes', () {
    final List<PortionMeasure> measures = parse(icebergRows, '11252');

    test('the two cup rows come through and the rest do not', () {
      expect(measures, hasLength(2));
      expect(
        measures.map((PortionMeasure m) => m.grams),
        containsAll(<double>[57, 72]),
      );
    });

    test('heads and leaves are left alone, not read as volumes', () {
      // "1 head, large" at 755 g would be a catastrophic cup.
      expect(
        measures.every((PortionMeasure m) => m.portion.kind == UnitKind.volume),
        isTrue,
      );
    });

    test('an NLEA serving states no unit and is refused', () {
      expect(measures.any((PortionMeasure m) => m.grams == 89), isFalse);
    });

    test('the chopped row keeps the wording that makes it chopped', () {
      final PortionMeasure chopped = measures.firstWhere(
        (PortionMeasure m) => m.grams == 57,
      );

      expect(chopped.preparation, contains('chopped'));
      expect(chopped.portion.preferredUnit, Units.cup);
      expect(chopped.basis, EdibleBasis.loose, reason: 'loosely packed');
    });

    test('the shredded row is a different form, not a second opinion', () {
      final PortionMeasure shredded = measures.firstWhere(
        (PortionMeasure m) => m.grams == 72,
      );
      final PortionMeasure chopped = measures.firstWhere(
        (PortionMeasure m) => m.grams == 57,
      );

      expect(shredded.preparation, 'shredded');
      expect(shredded.describesSameFormAs(chopped), isFalse);
    });

    test('two cups chopped is 114 g, the figure the packet names', () {
      final PortionMeasure chopped = measures.firstWhere(
        (PortionMeasure m) => m.grams == 57,
      );

      expect(chopped.gramsFor(Quantity.of(2, Units.cup)), 114);
    });
  });

  group('sunflower kernels, where the shells are the trap', () {
    final List<PortionMeasure> measures = parse(sunflowerRows, '12036');

    test('both cup rows parse, three times apart', () {
      expect(measures, hasLength(2));
      expect(
        measures.map((PortionMeasure m) => m.grams),
        containsAll(<double>[140, 46]),
      );
    });

    test('the in-shell yield is marked as such, never as a plain cup', () {
      final PortionMeasure hulls = measures.firstWhere(
        (PortionMeasure m) => m.grams == 46,
      );

      expect(hulls.basis, EdibleBasis.inShell);
    });

    test('the kernels row stays unqualified', () {
      final PortionMeasure kernels = measures.firstWhere(
        (PortionMeasure m) => m.grams == 140,
      );

      expect(kernels.basis, EdibleBasis.unspecified);
      expect(kernels.preparation, isNull);
      expect(kernels.gramsFor(Quantity.of(1, Units.tbsp)), 8.75);
    });
  });

  group('balsamic vinegar, where the rounded cup is the trap', () {
    final List<PortionMeasure> measures = parse(balsamicRows, '2069');

    test('all three volume rows parse', () {
      expect(measures, hasLength(3));
    });

    test('the tablespoon row gives exactly 32 g for two tablespoons', () {
      final PortionMeasure tbsp = measures.firstWhere(
        (PortionMeasure m) => m.statesUnit(Units.tbsp),
      );

      expect(tbsp.gramsFor(Quantity.of(2, Units.tbsp)), 32);
    });

    test('the cup row would have given 31.875 g, and that is the point', () {
      // USDA states 255 g per cup, rounded to the cup. Dividing it by eight
      // multiplies that rounding back up. The acceptance packet's rule — the
      // matching spoon measure takes precedence over a separately rounded
      // cup value — exists because of exactly this record.
      final PortionMeasure cup = measures.firstWhere(
        (PortionMeasure m) => m.statesUnit(Units.cup),
      );

      expect(cup.gramsFor(Quantity.of(2, Units.tbsp)), 31.875);
      expect(cup.gramsFor(Quantity.of(2, Units.tbsp)), isNot(32));
    });

    test('a teaspoon row disagrees with the tablespoon row too', () {
      // 5.3 x 3 = 15.9, not 16. Three roundings of a small number.
      final PortionMeasure tsp = measures.firstWhere(
        (PortionMeasure m) => m.statesUnit(Units.tsp),
      );

      expect(tsp.gramsFor(Quantity.of(1, Units.tbsp)), closeTo(15.9, 1e-9));
    });
  });

  group('raisins, where most rows are not measures at all', () {
    final List<PortionMeasure> measures = parse(raisinRows, '9298');

    test('only the two cup rows survive', () {
      expect(measures, hasLength(2));
      expect(
        measures.map((PortionMeasure m) => m.grams),
        containsAll(<double>[145, 165]),
      );
    });

    test('a miniature box is not half a fluid ounce', () {
      // "miniature box (.5 oz)" contains a unit word. Reading it as one
      // would turn a box of raisins into a fluid measure.
      expect(measures.any((PortionMeasure m) => m.grams == 14), isFalse);
      expect(measures.any((PortionMeasure m) => m.grams == 43), isFalse);
    });

    test('a count of 50 raisins is not a volume', () {
      expect(measures.any((PortionMeasure m) => m.grams == 26), isFalse);
    });

    test('packed and not packed are told apart, not averaged', () {
      final PortionMeasure packed = measures.firstWhere(
        (PortionMeasure m) => m.grams == 165,
      );
      final PortionMeasure loose = measures.firstWhere(
        (PortionMeasure m) => m.grams == 145,
      );

      expect(packed.basis, EdibleBasis.packed);
      expect(loose.basis, EdibleBasis.loose);
      expect(packed.describesSameFormAs(loose), isFalse);
    });

    test('two tablespoons of the loose row is 18.125 g', () {
      final PortionMeasure loose = measures.firstWhere(
        (PortionMeasure m) => m.grams == 145,
      );

      expect(loose.gramsFor(Quantity.of(2, Units.tbsp)), 18.125);
    });
  });

  group('rows that must never become a measure', () {
    test('a nonpositive or missing weight is refused', () {
      expect(parse(<UsdaPortionRow>[row(1, 'cup', 0)], 'x'), isEmpty);
      expect(parse(<UsdaPortionRow>[row(1, 'cup', -5)], 'x'), isEmpty);
      expect(
        parse(<UsdaPortionRow>[
          const UsdaPortionRow(amount: 1, modifier: 'cup', gramWeight: null),
        ], 'x'),
        isEmpty,
      );
    });

    test('a zero portion is refused', () {
      expect(parse(<UsdaPortionRow>[row(0, 'cup', 57)], 'x'), isEmpty);
    });

    test('an implausible density is a misparse, not a light food', () {
      // A cup weighing 2 kg, or a hundredth of a gram.
      expect(parse(<UsdaPortionRow>[row(1, 'cup', 2000)], 'x'), isEmpty);
      expect(parse(<UsdaPortionRow>[row(1, 'cup', 0.01)], 'x'), isEmpty);
    });

    test('an unrecognised unit word yields nothing rather than a guess', () {
      expect(parse(<UsdaPortionRow>[row(1, 'serving', 30)], 'x'), isEmpty);
      expect(parse(<UsdaPortionRow>[row(1, 'piece', 30)], 'x'), isEmpty);
      expect(parse(<UsdaPortionRow>[row(1, null, 30)], 'x'), isEmpty);
    });

    test('the same form twice is a duplicate, not a second opinion', () {
      final List<PortionMeasure> measures = parse(<UsdaPortionRow>[
        row(1, 'cup', 140),
        row(1, 'cup', 150),
      ], 'x');

      expect(measures, hasLength(1));
      expect(
        measures.single.grams,
        140,
        reason: 'first wins; nothing averages',
      );
    });

    test('every measure carries the identity it came from', () {
      final PortionMeasure measure = parse(balsamicRows, '2069').first;

      expect(measure.source.locator, 'usda-sr-legacy:2069');
      expect(measure.source.version, 'SR Legacy 2019-04-01');
      expect(measure.source.kind, MeasureSourceKind.usda);
    });
  });
}
