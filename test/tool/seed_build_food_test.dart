import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/foods/us_pack_conventions.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/recipes/macro_calculator.dart';
import 'package:hearth/domain/units/mass_display_mode.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../tool/seeder/batch.dart';
import '../../tool/seeder/build_food.dart';
import '../support/fixtures.dart';

/// A reviewed row becoming a food the app can actually answer with.
///
/// The seeder is only worth having if a seeded food behaves like one made in
/// the editor, so these assert against the real `MacroCalculator` rather than
/// against the builder's own idea of what it produced. The worked example is
/// the first batch: a Del Monte 15.25 oz can, 1/2 cup servings, 3.5 to the
/// can — so "2 cans" is seven servings and 420 kcal, and nothing but the
/// package relationship can get there.
void main() {
  const String household = 'household-1';

  SeedFood cornRow({
    double? servingsPerPackage = 3.5,
    List<SeedServing>? servings,
    RowDecision decision = RowDecision.approved,
  }) => SeedFood(
    name: 'Whole Kernel Corn, 50% Less Sodium',
    brand: 'Del Monte',
    barcode: '024000163053',
    packAmount: 15.25,
    packUnitId: 'oz',
    category: PackCategory.cannedOrJarred,
    servingsPerPackage: servingsPerPackage,
    decision: decision,
    servings:
        servings ??
        const <SeedServing>[
          SeedServing(
            label: '1/2 cup',
            amount: 0.5,
            unitId: 'cup',
            kcal: 60,
            proteinG: 1,
            carbG: 13,
            fatG: 0.5,
            fiberG: 2,
            sodiumMg: 180,
          ),
        ],
  );

  group('a can of corn', () {
    test('reads in ounces and never in pounds', () {
      final Food food = SeedFoodBuilder.build(
        cornRow(),
        householdId: household,
      ).food!;

      expect(food.massDisplayMode, MassDisplayMode.ounces);
      expect(food.packSize?.preferredUnit, Units.ounce);
      expect(food.packSize?.amountIn(Units.ounce), closeTo(15.25, 1e-9));
    });

    test('carries a package relationship the server would accept', () {
      final Food food = SeedFoodBuilder.build(
        cornRow(),
        householdId: household,
      ).food!;

      expect(food.packageNutrition?.isValid, isTrue);
      expect(food.activePackageServing, isNotNull);
      expect(food.servingsPerActivePackage, closeTo(3.5, 1e-9));
    });

    test('answers "2 cans" with the can’s own serving count', () {
      // The whole point. 2 cans x 3.5 servings = 7 x 60 kcal = 420.
      final Food food = SeedFoodBuilder.build(
        cornRow(),
        householdId: household,
      ).food!;

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient('corn', amount: 2, unit: Units.can, foodId: food.id),
        food: food,
      );

      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.servingCount, closeTo(7, 1e-9));
      expect(result.macros.kcal, closeTo(420, 1e-9));
      expect(result.macros.carbG, closeTo(91, 1e-9));
      expect(result.macros.fiberG, closeTo(14, 1e-9));
    });

    test('and a half can is half of it, not a refusal', () {
      final Food food = SeedFoodBuilder.build(
        cornRow(),
        householdId: household,
      ).food!;

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient('corn', amount: 0.5, unit: Units.can, foodId: food.id),
        food: food,
      );

      expect(result.macros.kcal, closeTo(105, 1e-9));
    });

    test('without a reviewed count it says so, and "2 cans" is a gap', () {
      // A missing servings-per-package is the difference between answering
      // and guessing. §4: missing data flags, never blocks — and never
      // invents a number.
      final ({Food? food, List<String> problems}) built = SeedFoodBuilder.build(
        cornRow(servingsPerPackage: null),
        householdId: household,
      );

      expect(built.food, isNotNull);
      expect(built.food!.packageNutrition, isNull);
      expect(built.problems.join(' '), contains('servings-per-package'));

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient(
          'corn',
          amount: 2,
          unit: Units.can,
          foodId: built.food!.id,
        ),
        food: built.food,
      );

      expect(
        result.isDataGap,
        isTrue,
        reason: 'a can with no reviewed count must be a gap, not a number',
      );
      expect(result.macros.kcal, 0);
    });

    test('a label with no cup reading cannot anchor the relationship', () {
      // Version 1 needs a volume serving against a mass package, because
      // that pair is what implies a density. A gram-only label gets no
      // relationship rather than a fabricated one.
      final ({Food? food, List<String> problems}) built = SeedFoodBuilder.build(
        cornRow(
          servings: const <SeedServing>[
            SeedServing(
              label: '125 g',
              amount: 125,
              unitId: 'g',
              kcal: 60,
              proteinG: 1,
              carbG: 13,
              fatG: 0.5,
            ),
          ],
        ),
        householdId: household,
      );

      expect(built.food!.packageNutrition, isNull);
      expect(built.problems.join(' '), contains('volume serving'));
    });
  });

  group('fresh meat', () {
    SeedFood chickenRow() => const SeedFood(
      name: 'Boneless Skinless Chicken Breast',
      packAmount: 1.25,
      packUnitId: 'lb',
      category: PackCategory.freshMeat,
      decision: RowDecision.approved,
      servings: <SeedServing>[
        SeedServing(
          label: '4 oz',
          amount: 4,
          unitId: 'oz',
          kcal: 120,
          proteinG: 26,
          carbG: 0,
          fatG: 1.5,
        ),
      ],
    );

    test('runs the pound-and-ounce ladder and packs in pounds', () {
      final Food food = SeedFoodBuilder.build(
        chickenRow(),
        householdId: household,
      ).food!;

      expect(food.massDisplayMode, MassDisplayMode.weight);
      expect(food.packSize?.preferredUnit, Units.pound);
    });

    test('answers an ounce line from the label', () {
      final Food food = SeedFoodBuilder.build(
        chickenRow(),
        householdId: household,
      ).food!;

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient(
          'chicken breast',
          amount: 8,
          unit: Units.ounce,
          foodId: food.id,
        ),
        food: food,
      );

      expect(result.status, IngredientMacroStatus.resolved);
      expect(result.macros.kcal, closeTo(240, 1e-9));
    });

    test('but "1 can of chicken breast" is a gap, not a number', () {
      // An impossible container. Fresh meat has no package relationship, so
      // the count path finds nothing and nothing else may stand in for it.
      final Food food = SeedFoodBuilder.build(
        chickenRow(),
        householdId: household,
      ).food!;

      final IngredientMacros result = MacroCalculator.forIngredient(
        anIngredient(
          'chicken breast',
          amount: 1,
          unit: Units.can,
          foodId: food.id,
        ),
        food: food,
      );

      expect(result.isDataGap, isTrue);
      expect(result.macros.kcal, 0);
    });
  });

  group('the builder refuses rather than guesses', () {
    test('a row with no category produces no food', () {
      final ({Food? food, List<String> problems}) built = SeedFoodBuilder.build(
        const SeedFood(name: 'Mystery', decision: RowDecision.approved),
        householdId: household,
      );

      expect(built.food, isNull);
      expect(built.problems, contains('no pack category'));
    });

    test('an unknown unit is reported, not silently dropped', () {
      final ({Food? food, List<String> problems}) built = SeedFoodBuilder.build(
        cornRow(
          servings: const <SeedServing>[
            SeedServing(
              label: 'one scoopful',
              amount: 1,
              unitId: 'scoopful',
              kcal: 60,
              proteinG: 1,
              carbG: 13,
              fatG: 0.5,
            ),
          ],
        ),
        householdId: household,
      );

      expect(built.problems.join(' '), contains('unknown unit'));
    });
  });
}
