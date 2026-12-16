import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/units/portion_measure.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

/// The five published references the acceptance packet names, as measures.
PortionMeasure measure({
  required num portion,
  required Unit unit,
  required double grams,
  String? preparation,
  EdibleBasis basis = EdibleBasis.unspecified,
  MeasureSourceKind kind = MeasureSourceKind.usda,
  String? locator,
  bool isApproximate = false,
}) => PortionMeasure(
  portion: Quantity.of(portion, unit),
  grams: grams,
  preparation: preparation,
  basis: basis,
  isApproximate: isApproximate,
  source: MeasureSource(kind: kind, locator: locator, version: 'SR28'),
);

void main() {
  group('scaling a documented portion', () {
    test('two cups of chopped iceberg weigh 114 g, from a 57 g cup', () {
      final PortionMeasure iceberg = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: 'chopped',
        locator: '11252',
      );

      expect(iceberg.gramsFor(Quantity.of(2, Units.cup)), 114);
    });

    test('two tablespoons of raisins come off a cup row at 18.125 g', () {
      // 145 g per unpacked cup; 2 tbsp is an exact eighth of a cup, so this
      // is a whole number of sixteenths and must not drift.
      final PortionMeasure raisins = measure(
        portion: 1,
        unit: Units.cup,
        grams: 145,
        preparation: 'seedless, not packed',
        basis: EdibleBasis.loose,
        locator: '09298',
      );

      expect(raisins.gramsFor(Quantity.of(2, Units.tbsp)), 18.125);
    });

    test('one tablespoon of sunflower kernels is 8.75 g of a 140 g cup', () {
      final PortionMeasure kernels = measure(
        portion: 1,
        unit: Units.cup,
        grams: 140,
        preparation: 'dried kernels without hulls',
        basis: EdibleBasis.shelled,
        locator: '12036',
      );

      expect(kernels.gramsFor(Quantity.of(1, Units.tbsp)), 8.75);
    });

    test('a tablespoon row answers two tablespoons without touching cups', () {
      final PortionMeasure balsamic = measure(
        portion: 1,
        unit: Units.tbsp,
        grams: 16,
        preparation: 'plain balsamic',
        locator: '02069',
      );

      expect(balsamic.gramsFor(Quantity.of(2, Units.tbsp)), 32);
    });

    test('the same figure comes back whichever equivalent unit asks', () {
      final PortionMeasure iceberg = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: 'chopped',
      );

      // 1 cup = 16 tbsp = 48 tsp. All three spellings of the same amount.
      expect(iceberg.gramsFor(Quantity.of(1, Units.cup)), 57);
      expect(iceberg.gramsFor(Quantity.of(16, Units.tbsp)), 57);
      expect(iceberg.gramsFor(Quantity.of(48, Units.tsp)), 57);
    });

    test('a half-cup row weighing 70 g means 70 g for that half cup', () {
      // The packet's own sentence. The weight is not pre-divided on the way
      // in, so a half-cup row answers a half cup with its own number and a
      // whole cup with exactly twice it.
      final PortionMeasure half = measure(
        portion: 0.5,
        unit: Units.cup,
        grams: 70,
      );

      expect(half.gramsFor(Quantity.of(0.5, Units.cup)), 70);
      expect(half.gramsFor(Quantity.of(1, Units.cup)), 140);
    });

    test('scaling happens once, so 2x the amount is exactly 2x the weight', () {
      final PortionMeasure kernels = measure(
        portion: 1,
        unit: Units.cup,
        grams: 140,
      );

      final double single = kernels.gramsFor(Quantity.of(1, Units.tbsp))!;
      final double doubled = kernels.gramsFor(Quantity.of(2, Units.tbsp))!;

      expect(doubled, single * 2);
      expect(doubled, 17.5);
    });
  });

  group('what a measure refuses to answer', () {
    final PortionMeasure cupRow = measure(
      portion: 1,
      unit: Units.cup,
      grams: 57,
    );

    test('a volume measure says nothing about a weight', () {
      // Three ounces of chicken must never be read through a cup row. This
      // refusal is the fluid-ounce bug, caught at the type.
      expect(cupRow.gramsFor(Quantity.of(3, Units.ounce)), isNull);
    });

    test('a volume measure says nothing about a count', () {
      expect(cupRow.gramsFor(Quantity.of(2, Units.item)), isNull);
    });

    test('a zero or negative weight is a broken row, not a light one', () {
      expect(measure(portion: 1, unit: Units.cup, grams: 0).isUsable, isFalse);
      expect(measure(portion: 1, unit: Units.cup, grams: -5).isUsable, isFalse);
      expect(
        measure(
          portion: 1,
          unit: Units.cup,
          grams: 0,
        ).gramsFor(Quantity.of(2, Units.cup)),
        isNull,
      );
    });

    test('a zero portion cannot be scaled from', () {
      final PortionMeasure broken = measure(
        portion: 0,
        unit: Units.cup,
        grams: 57,
      );

      expect(broken.isUsable, isFalse);
      expect(broken.gramsFor(Quantity.of(2, Units.cup)), isNull);
    });

    test('a non-finite weight is rejected', () {
      expect(
        measure(portion: 1, unit: Units.cup, grams: double.nan).isUsable,
        isFalse,
      );
      expect(
        measure(portion: 1, unit: Units.cup, grams: double.infinity).isUsable,
        isFalse,
      );
    });
  });

  group('two measures describing the same thing', () {
    test('chopped and shredded are different claims', () {
      final PortionMeasure chopped = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: 'chopped',
      );
      final PortionMeasure shredded = measure(
        portion: 1,
        unit: Units.cup,
        grams: 72,
        preparation: 'shredded',
      );

      expect(chopped.describesSameFormAs(shredded), isFalse);
    });

    test('"chopped" is not "chopped or torn"', () {
      // The recipe line says one thing and the reference says another. They
      // are close enough to tempt a match and that is exactly why this is a
      // choice for the cook rather than a substitution for the app.
      final PortionMeasure chopped = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: 'chopped',
      );
      final PortionMeasure choppedOrTorn = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: 'chopped or torn',
      );

      expect(chopped.describesSameFormAs(choppedOrTorn), isFalse);
    });

    test('casing and surrounding space do not make a new form', () {
      final PortionMeasure lower = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: 'chopped',
      );
      final PortionMeasure shouty = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        preparation: '  Chopped ',
      );

      expect(lower.describesSameFormAs(shouty), isTrue);
    });

    test('shelled kernels and in-shell seeds are never interchangeable', () {
      final PortionMeasure kernels = measure(
        portion: 1,
        unit: Units.cup,
        grams: 140,
        basis: EdibleBasis.shelled,
      );
      final PortionMeasure inShell = measure(
        portion: 1,
        unit: Units.cup,
        grams: 46,
        basis: EdibleBasis.inShell,
      );

      expect(kernels.describesSameFormAs(inShell), isFalse);
    });

    test('an unrecorded basis never passes as a recorded one', () {
      // An old row that never said whether it was drained cannot start
      // claiming to be, which is how an upgrade would silently rewrite
      // history.
      final PortionMeasure silent = measure(
        portion: 1,
        unit: Units.cup,
        grams: 150,
      );
      final PortionMeasure drained = measure(
        portion: 1,
        unit: Units.cup,
        grams: 150,
        basis: EdibleBasis.drained,
      );

      expect(silent.describesSameFormAs(drained), isFalse);
    });
  });

  group('exactness and provenance', () {
    test('a tablespoon row knows it states tablespoons', () {
      final PortionMeasure tbspRow = measure(
        portion: 1,
        unit: Units.tbsp,
        grams: 16,
      );

      expect(tbspRow.statesUnit(Units.tbsp), isTrue);
      expect(tbspRow.statesUnit(Units.cup), isFalse);
    });

    test('an AI number stays an estimate however it is confirmed', () {
      final PortionMeasure proposed = measure(
        portion: 1,
        unit: Units.cup,
        grams: 57,
        kind: MeasureSourceKind.aiEstimate,
        isApproximate: false,
      );

      expect(proposed.isEstimate, isTrue);
      expect(proposed.source.isAlwaysEstimate, isTrue);
    });

    test('a borrowed generic reference reads as an estimate', () {
      final PortionMeasure borrowed = measure(
        portion: 1,
        unit: Units.cup,
        grams: 145,
        isApproximate: true,
      );

      expect(borrowed.isEstimate, isTrue);
    });

    test('a measured household weight is not an estimate', () {
      final PortionMeasure weighed = measure(
        portion: 2,
        unit: Units.cup,
        grams: 100,
        kind: MeasureSourceKind.householdMeasured,
      );

      expect(weighed.isEstimate, isFalse);
    });
  });
}
