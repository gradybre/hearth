import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/plan/entry_resolver.dart';
import 'package:hearth/features/plan/log_sheet.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

Food _rice() =>
    aFoodPer100g('Rice', id: 'rice', kcal: 200, protein: 10, carbs: 30, fat: 5);

/// [missing] adds one unmatched line beside the matched rice — a partial
/// recipe. [allMissing] drops the rice, so every line is a data gap and
/// nothing can be counted. [nothingToCount] keeps every line but marks each
/// one no-match-needed, which is not a gap at all: the total really is zero.
Recipe _recipe({
  bool missing = false,
  bool allMissing = false,
  bool nothingToCount = false,
}) => aRecipe(
  id: 'recipe',
  title: 'Rice supper',
  servings: 4,
  ingredients: <RecipeIngredient>[
    if (nothingToCount) ...<RecipeIngredient>[
      anIngredient('Water', needsNoMatch: true),
      anIngredient('Ice', needsNoMatch: true),
    ] else ...<RecipeIngredient>[
      if (!allMissing)
        anIngredient('Rice', amount: 400, unit: Units.gram, foodId: 'rice'),
      if (missing || allMissing)
        anIngredient('Sauce', amount: 100, unit: Units.gram),
    ],
  ],
);

Future<void> _open(
  WidgetTester tester, {
  bool frozen = false,
  bool missingSnapshot = false,
  bool missing = false,
  bool allMissing = false,
  bool nothingToCount = false,
  Size size = const Size(500, 1600),
  double scale = 1,
}) async {
  final Food food = _rice();
  final Recipe recipe = _recipe(
    missing: missing,
    allMissing: allMissing,
    nothingToCount: nothingToCount,
  );
  MealPlanEntry entry = const MealPlanEntry(
    id: 'entry',
    dayId: 'day',
    slot: MealSlot.dinner,
    refType: PlanRefType.recipe,
    refId: 'recipe',
    servings: 1,
  );
  if (frozen) {
    entry = entry.log(
      liveMacros: const Macros(kcal: 123, proteinG: 7),
      at: DateTime.utc(2026, 9, 30),
      label: 'Rice supper as eaten',
      coverage: const NutrientCoverage.notRecorded(),
    );
  }
  if (missingSnapshot) {
    entry = MealPlanEntry(
      id: entry.id,
      dayId: entry.dayId,
      slot: entry.slot,
      refType: entry.refType,
      refId: entry.refId,
      servings: entry.servings,
      isLogged: true,
      loggedAt: DateTime.utc(2026, 9, 30),
    );
  }
  await pumpHearthApp(
    tester,
    recipes: <Recipe>[recipe],
    foods: <Food>[food],
    size: size,
    textScale: scale,
  );
  unawaited(
    showLogSheet(
      tester.element(find.byType(Scaffold).first),
      date: DateTime(2026, 9, 30),
      slot: MealSlot.dinner,
      existing: EntryResolver.resolve(
        entry,
        recipes: <String, Recipe>{recipe.id: recipe},
        foods: <String, Food>{food.id: food},
      ),
    ),
  );
  await pumpFrames(tester);
}

void main() {
  testWidgets(
    'missing snapshot never labels current recipe as saved nutrition',
    (WidgetTester tester) async {
      await _open(tester, missingSnapshot: true);
      expect(
        find.text('Saved nutrition is unavailable for this meal.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your portion · saved nutrition'),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.textContaining('200 kcal'),
        ),
        findsNothing,
      );
      expect(find.textContaining('Whole dish'), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Update logged portion'),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets(
    'recipe portion review distinguishes serving, whole dish and typed portion',
    (WidgetTester tester) async {
      await _open(tester);
      expect(find.textContaining('Per serving · 200 kcal'), findsOneWidget);
      expect(
        find.textContaining('Whole dish (4 servings) · 800 kcal'),
        findsOneWidget,
      );
      expect(find.textContaining('Your portion · 200 kcal'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '0.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpFrames(tester);
      expect(find.textContaining('Your portion · 100 kcal'), findsOneWidget);
      expect(find.textContaining('Per serving · 200 kcal'), findsOneWidget);
      expect(
        find.textContaining('Whole dish (4 servings) · 800 kcal'),
        findsOneWidget,
      );
    },
  );

  testWidgets('partial recipe totals remain explicitly known amounts', (
    WidgetTester tester,
  ) async {
    await _open(tester, missing: true);
    expect(
      find.text('Known nutrition · some ingredients are not counted'),
      findsOneWidget,
    );
    // Was "... F 5 g (known)". This file's own word for partial, and
    // three other files each had a different one (review N03). One
    // phrase now, on the calorie figure the macros break down — and "or
    // more" says what "(known)" was trying to.
    expect(
      find.textContaining(
        'Your portion · 200 kcal or more · P 10 g · C 30 g · F 5 g',
      ),
      findsOneWidget,
    );
  });

  testWidgets('historical recipe correction never shows today’s whole dish', (
    WidgetTester tester,
  ) async {
    await _open(tester, frozen: true);
    expect(
      find.textContaining('Your portion · saved nutrition · 123 kcal'),
      findsOneWidget,
    );
    expect(find.textContaining('Whole dish'), findsNothing);
    expect(find.textContaining('Per serving'), findsNothing);
    await tester.enterText(find.byType(TextField).last, '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pumpFrames(tester);
    expect(
      find.textContaining('Your portion · saved nutrition · 246 kcal'),
      findsOneWidget,
    );
    expect(find.textContaining('800 kcal'), findsNothing);
  });

  // The two lines were decided by independent `if`s: one on `isIncomplete`,
  // the other on whether anything resolved. A recipe where *every* line is a
  // gap satisfies both, so the sheet said "Known nutrition" and "Nutrition
  // unavailable" one under the other and left the reader to pick.
  testWidgets('a wholly unmatched recipe does not also claim known nutrition', (
    WidgetTester tester,
  ) async {
    await _open(tester, allMissing: true);
    expect(
      find.text('Nutrition unavailable · no ingredients could be counted'),
      findsOneWidget,
    );
    expect(
      find.text('Known nutrition · some ingredients are not counted'),
      findsNothing,
    );
  });

  // Same distinction as `ResolvedEntry.hasKnownNutrition`: no line resolved is
  // not the same as nothing known. Water and ice are deliberate exclusions,
  // not gaps, so the honest answer is zero rather than "unavailable".
  testWidgets('a recipe with nothing to count reads as zero, not unavailable', (
    WidgetTester tester,
  ) async {
    await _open(tester, nothingToCount: true);
    expect(
      find.text('Nutrition unavailable · no ingredients could be counted'),
      findsNothing,
    );
    expect(
      find.text('Known nutrition · some ingredients are not counted'),
      findsNothing,
    );
    expect(find.textContaining('Your portion · 0 kcal'), findsOneWidget);
  });

  testWidgets('basis wording and portion actions stay reachable at 3×', (
    WidgetTester tester,
  ) async {
    await _open(tester, missing: true, size: const Size(320, 568), scale: 3);
    final SweepTools tools = SweepTools(tester);
    await tools.bring(find.textContaining('Whole dish (4 servings)'));
    await tools.bring(find.textContaining('Your portion · 200 kcal'));
    await tools.bring(find.text('Save planned portion'));
    expect(find.text('Save planned portion').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
