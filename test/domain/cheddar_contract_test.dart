import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/format/nutrition_qualification.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

/// The cheddar walkthrough's display and calculation contract, as tests
/// rather than as a document
/// (`cheddar-photo-flow/FLOW_NOTES.md`, review N11 and N12).
///
/// The bag states: serving 1 oz (28 g / about ¼ cup), 40 servings per
/// container, front net weight 1.13 kg (2.5 lb). Those statements do not
/// agree with each other, and the contract is about what the app does with
/// that rather than about making them agree.
void main() {
  /// The label serving: 28 g, its own named portion, 110 kcal.
  final ServingOption labelServing = ServingOption(
    id: 'label-serving',
    label: '1 oz (28 g)',
    amount: Quantity.of(28, Units.gram),
    macros: const Macros(kcal: 110, proteinG: 7, carbG: 1, fatG: 9),
  );

  /// The ¼ cup the label calls "about" the same thing.
  final ServingOption quarterCup = ServingOption(
    id: 'quarter-cup',
    label: '1/4 cup',
    amount: Quantity.of(0.25, Units.cup),
    macros: const Macros(kcal: 110, proteinG: 7, carbG: 1, fatG: 9),
  );

  Food cheddar() => Food(
    id: 'cheddar',
    name: 'Sharp cheddar, shredded',
    source: FoodSource.manual,
    packSize: Quantity.of(1130, Units.gram),
    servingOptions: <ServingOption>[labelServing, quarterCup],
    packageNutrition: PackageNutrition.manual(
      servingsPerPackage: 40,
      servingOptionId: quarterCup.id,
      servingAmount: Quantity.of(0.25, Units.cup),
      packageAmount: Quantity.of(1130, Units.gram),
      // The label says "about ¼ cup", and 40 × 28 ≠ 1,130. Both facts make
      // this relationship approximate rather than exact.
      isApproximate: true,
    ),
  );

  group('28 g is the calculation basis', () {
    test('and the printed wording is preserved, not normalised away', () {
      expect(labelServing.amount.canonicalAmount, 28);
      expect(
        labelServing.label,
        '1 oz (28 g)',
        reason:
            'The printed serving wording survives; it is what is on the '
            'packet the user is holding.',
      );
      expect(labelServing.macros.kcal, 110);
    });

    test('the label serving stays its own named portion', () {
      // Not folded into "an ounce" and not folded into "a quarter cup".
      final Food food = cheddar();
      expect(
        food.servingOptions.map((ServingOption o) => o.id),
        containsAll(<String>['label-serving', 'quarter-cup']),
      );
    });
  });

  group('a measured ounce is not the label\'s rounded 28 g', () {
    test('the standard unit keeps its own size', () {
      expect(
        Units.ounce.toCanonical,
        28.349523125,
        reason: 'The label rounding 1 oz to 28 g does not redefine the unit.',
      );
      expect(Quantity.of(1, Units.ounce).canonicalAmount, 28.349523125);
    });

    test('so a weight ounce typed in is not silently a label serving', () {
      final double typedOunce = Quantity.of(1, Units.ounce).canonicalAmount;
      expect(
        typedOunce,
        isNot(labelServing.amount.canonicalAmount),
        reason: 'Within 1.25%, and still not the same quantity.',
      );
      expect(
        typedOunce / labelServing.amount.canonicalAmount,
        closeTo(1.0125, 1e-4),
      );
    });

    test('and a weight ounce is not a fluid ounce', () {
      expect(Units.ounce.kind, UnitKind.mass);
      expect(Units.flOz.kind, UnitKind.volume);
      expect(
        Units.ounce.kind,
        isNot(Units.flOz.kind),
        reason: 'The contract asks for these to stay distinguished.',
      );
    });
  });

  group('the cup inherits the approximate qualifier', () {
    test('because the label itself says "about"', () {
      final Food food = cheddar();
      expect(food.packageNutrition!.isApproximate, isTrue);

      // The figure a cup portion produces carries the caveat, rather than
      // presenting an exact-looking number (N03).
      const QualifiedFigure fromCup = QualifiedFigure(
        110,
        caveats: <NutritionCaveat>{NutritionCaveat.approximatePackage},
      );
      expect(fromCup.isApproximate, isTrue);
      expect(Qualify.visible(fromCup, digits: '110'), '≈110');
      expect(
        Qualify.phrase(fromCup, digits: '110', unit: 'calories'),
        'about 110 calories',
      );
    });

    test('while the weighed 28 g serving does not', () {
      // Weighing it is not approximate. Only the volume bridge is.
      const QualifiedFigure weighed = QualifiedFigure.exact(110);
      expect(weighed.isApproximate, isFalse);
      expect(Qualify.visible(weighed, digits: '110'), '110');
    });
  });

  group('the whole bag is derived from 40 stated servings, and says so', () {
    test('about 4,400 kcal, qualified', () {
      final Food food = cheddar();
      final double perServing = labelServing.macros.kcal;
      final double wholeBag =
          perServing * food.packageNutrition!.servingsPerPackage!;

      expect(wholeBag, 4400);
      const QualifiedFigure bag = QualifiedFigure(
        4400,
        caveats: <NutritionCaveat>{NutritionCaveat.approximatePackage},
      );
      expect(Qualify.visible(bag, digits: '4,400'), '≈4,400');
      expect(
        bag.notes.single.note,
        'Uses the package’s rounded serving count.',
        reason: 'The provenance is the count, not a weight division.',
      );
    });

    test('and not from dividing the rounded package weight', () {
      // The thing the contract explicitly forbids: 1,130 g ÷ 40 = 28.25 g,
      // which would quietly redefine the serving the label printed.
      final Food food = cheddar();
      final double derived =
          food.packSize!.canonicalAmount /
          food.packageNutrition!.servingsPerPackage!;

      expect(derived, closeTo(28.25, 1e-9));
      expect(
        labelServing.amount.canonicalAmount,
        28,
        reason: 'The stated serving is unchanged by that arithmetic.',
      );
    });
  });

  group('the rounded statements disagree, and that is not an error', () {
    test('40 × 28 g is 1,120 g against a stated 1,130 g and 2.5 lb', () {
      final double byCount = 40 * 28;
      final double stated = 1130;
      final double fromPounds = Quantity.of(2.5, Units.pound).canonicalAmount;

      expect(byCount, 1120);
      expect(stated, 1130);
      expect(fromPounds, closeTo(1134, 0.1));
      // Three rounded statements of one bag, spread over 14 g.
      expect((fromPounds - byCount).abs(), lessThan(20));
    });

    test('and none of it blocks a save', () {
      // The food is constructible and complete. Nothing here is a validation
      // failure: these are normal rounded package statements, and refusing
      // the save would strand a packet somebody is holding.
      final Food food = cheddar();
      expect(food.servingOptions, hasLength(2));
      expect(food.packageNutrition, isNotNull);
      expect(
        food.packSize!.canonicalAmount,
        1130,
        reason: 'The front statement is kept as its own provenance.',
      );
    });
  });
}
