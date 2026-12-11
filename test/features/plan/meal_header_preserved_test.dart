import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// The compact meal header stays as it is (review N22).
///
/// The December review drew an expanded meal header, and Brendan rejected it:
/// the name on the left, kcal, Protein, Carbs and Fat in columns beside it,
/// and Add on the right is what this screen keeps. That decision is recorded
/// in `SUPERSEDED_VISUALS.md`, which is a sentence in a document — and a
/// sentence does not stop a later change, so the arrangement is asserted
/// here instead.
///
/// Three things are load-bearing and each has cost something before:
///
/// * **All four figures, every time.** A meal is over or under on protein and
///   fine on everything else, and dropping a column to save room is how that
///   stops being visible.
/// * **The order.** Name, then kcal, Protein, Carbs, Fat, then Add. Columns
///   that reorder between meals cannot be read down the page.
/// * **The fallback keeps all four.** Below a width the row cannot hold, the
///   header stacks the title over a `Wrap` of the same four figures. It does
///   not shrink the text and it does not drop a macro.
void main() {
  const Macros oats = Macros(kcal: 412, proteinG: 21, carbG: 63, fatG: 9);

  Food food() => aFood(
    'Oats with berries',
    id: 'oats',
    servingOptions: <ServingOption>[
      aServing(id: 'oats-serving', amount: 100, unit: Units.gram, macros: oats),
    ],
  );

  MealPlanEntry entry(MealSlot slot, String id, {bool logged = true}) {
    final MealPlanEntry planned = MealPlanEntry(
      id: id,
      dayId: 'day',
      slot: slot,
      refType: PlanRefType.food,
      refId: 'oats',
      servingOptionId: 'oats-serving',
      servings: 1,
    );
    if (!logged) return planned;
    return planned.log(
      liveMacros: oats,
      at: DateTime.now().add(const Duration(hours: 8)),
      label: 'Oats with berries',
      coverage: const NutrientCoverage.allComplete(),
    );
  }

  Future<void> openDay(
    WidgetTester tester, {
    required List<MealPlanEntry> entries,
    double scale = 1,
    Size size = const Size(390, 1400),
  }) async {
    await pumpHearthApp(
      tester,
      size: size,
      textScale: scale,
      foods: <Food>[food()],
      entries: entries,
    );
    await SweepTools(tester).tab('Diary');
    await pumpFrames(tester, frames: 8);
  }

  testWidgets('name on the left, four figures beside it, Add on the right', (
    WidgetTester tester,
  ) async {
    await openDay(tester, entries: <MealPlanEntry>[entry(MealSlot.lunch, 'a')]);

    final Finder header = find.byKey(
      const ValueKey<String>('meal-totals-lunch'),
    );
    expect(header, findsOneWidget);

    double leftOf(Finder finder) => tester.getRect(finder.first).left;

    final Finder title = find.descendant(
      of: header,
      matching: find.text('Lunch'),
    );
    expect(title, findsOneWidget);

    // Every column, in order, to the right of the name.
    double previous = leftOf(title);
    for (final String label in <String>['kcal', 'Protein', 'Carbs', 'Fat']) {
      final Finder column = find.descendant(
        of: header,
        matching: find.text(label),
      );
      expect(column, findsOneWidget, reason: '$label must have its own column');
      final double at = leftOf(column);
      expect(at, greaterThan(previous), reason: '$label is out of order');
      previous = at;
    }

    final Finder add = find.descendant(
      of: header,
      matching: find.byTooltip('Add to lunch'),
    );
    expect(add, findsOneWidget);
    expect(
      leftOf(add),
      greaterThan(previous),
      reason: 'Add belongs at the right-hand end of the header',
    );
  });

  testWidgets('the four figures are the meal, not the day', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[
        entry(MealSlot.lunch, 'a'),
        entry(MealSlot.lunch, 'b'),
        entry(MealSlot.dinner, 'c'),
      ],
    );
    final Finder lunch = find.byKey(
      const ValueKey<String>('meal-totals-lunch'),
    );
    // Two servings of the same oats: 824 kcal, and the header reads the
    // meal's own subtotal rather than the day's 1,236.
    expect(
      find.descendant(of: lunch, matching: find.text('824')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lunch, matching: find.text('42 g')),
      findsOneWidget,
      reason: 'protein for the meal',
    );
  });

  testWidgets('a planned meal and a logged meal both get all four', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[
        entry(MealSlot.breakfast, 'a', logged: false),
        entry(MealSlot.lunch, 'b'),
      ],
    );
    for (final String slot in <String>['breakfast', 'lunch']) {
      final Finder header = find.byKey(ValueKey<String>('meal-totals-$slot'));
      for (final String label in <String>['kcal', 'Protein', 'Carbs', 'Fat']) {
        expect(
          find.descendant(of: header, matching: find.text(label)),
          findsOneWidget,
          reason: '$label is missing from $slot',
        );
      }
    }
  });

  testWidgets('a meal holding both says so, and keeps its figures', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[
        entry(MealSlot.lunch, 'a'),
        entry(MealSlot.lunch, 'b', logged: false),
      ],
    );
    expect(find.textContaining('Logged + planned'), findsOneWidget);
    final Finder header = find.byKey(
      const ValueKey<String>('meal-totals-lunch'),
    );
    expect(
      find.descendant(of: header, matching: find.text('824')),
      findsOneWidget,
    );
  });

  testWidgets('a meal it cannot cost says so, and still shows four columns', (
    WidgetTester tester,
  ) async {
    // A planned entry pointing at a food this device cannot resolve — the
    // ordinary shape of a gap. The header keeps all four columns and fills
    // them with em dashes rather than dropping them or printing zeros, and
    // the line underneath says the subtotal is not available.
    await openDay(
      tester,
      entries: const <MealPlanEntry>[
        MealPlanEntry(
          id: 'ghost',
          dayId: 'day',
          slot: MealSlot.dinner,
          refType: PlanRefType.food,
          refId: 'a-food-this-device-does-not-have',
          servings: 1,
        ),
      ],
    );
    final Finder header = find.byKey(
      const ValueKey<String>('meal-totals-dinner'),
    );
    for (final String label in <String>['kcal', 'Protein', 'Carbs', 'Fat']) {
      expect(
        find.descendant(of: header, matching: find.text(label)),
        findsOneWidget,
        reason: '$label must stay even when there is no figure for it',
      );
    }
    expect(
      find.descendant(of: header, matching: find.text('—')),
      findsNWidgets(4),
      reason: 'an unknown figure is a dash, never a zero (§6.3)',
    );
    expect(find.textContaining('unavailable'), findsWidgets);
  });

  testWidgets('at 3x the header stacks and still carries all four', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      scale: 3,
      size: const Size(320, 2400),
      entries: <MealPlanEntry>[entry(MealSlot.lunch, 'a')],
    );
    final Finder header = find.byKey(
      const ValueKey<String>('meal-totals-lunch'),
    );
    expect(
      find.descendant(of: header, matching: find.text('Lunch')),
      findsOneWidget,
    );
    // The stacked form writes the unit into each figure rather than heading
    // a column with it, so the four are read as whole phrases.
    for (final String reading in <String>[
      '412 kcal',
      'Protein 21 g',
      'Carbs 63 g',
      'Fat 9 g',
    ]) {
      expect(
        find.descendant(of: header, matching: find.text(reading)),
        findsOneWidget,
        reason: '"$reading" must survive at 3x',
      );
    }
    expect(
      find.descendant(of: header, matching: find.byTooltip('Add to lunch')),
      findsOneWidget,
    );
  });
}
