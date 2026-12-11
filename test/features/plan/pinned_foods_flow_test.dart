import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/pinned_food_store.dart';
import 'package:hearth/data/mappers/plan_mapper.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';

/// Review N13: a food somebody reaches for daily stays to hand, at the
/// portion they always log it as — and pinning stays a *personal* act,
/// distinct from the household ingredient default one row away.
void main() {
  final ServingOption pot = ServingOption(
    id: 'serving-pot',
    label: '170 g pot',
    amount: Quantity.of(170, Units.gram),
    macros: const Macros(kcal: 100, proteinG: 10),
  );
  final ServingOption spoon = ServingOption(
    id: 'serving-spoon',
    label: 'Tablespoon',
    amount: Quantity.of(15, Units.gram),
    macros: const Macros(kcal: 9),
  );
  Food yogurt({bool potRemoved = false}) => Food(
    id: 'yogurt',
    name: 'Skyr',
    source: FoodSource.manual,
    servingOptions: <ServingOption>[spoon, if (!potRemoved) pot],
  );

  Future<void> openLogSheet(WidgetTester tester) async {
    await tester.tap(find.text('Diary').last);
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('Add to breakfast'));
    await pumpFrames(tester);
  }

  testWidgets('a pin remembers the portion, and logs it in one tap', (
    WidgetTester tester,
  ) async {
    final db = await pumpHearthApp(tester, foods: <Food>[yogurt()]);
    await openLogSheet(tester);

    // Already listed under "Your foods"; no search needed.
    await tester.tap(find.text('Skyr').last);
    await pumpFrames(tester, frames: 12);

    // Pin it from the portion review, where the portion has just been set.
    final Finder pin = find.text('Pin for one-tap logging');
    await tester.ensureVisible(pin);
    await pumpFrames(tester);
    await tester.tap(pin);
    await pumpFrames(tester, frames: 12);
    expect(
      find.textContaining('Pinned to the top of this sheet'),
      findsOneWidget,
      reason:
          'Says where it went, in place: a snackbar from a modal sheet is '
          'drawn behind it.',
    );

    // Close and reopen: the pin is at the top of the sheet.
    Navigator.of(tester.element(find.byType(TextField).first)).pop();
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byTooltip('Add to breakfast'));
    await pumpFrames(tester);

    expect(find.text('Pinned'), findsOneWidget);
    expect(find.byTooltip('Log Skyr'), findsOneWidget);

    await tester.tap(find.byTooltip('Log Skyr'));
    await pumpFrames(tester, frames: 12);

    final rows = await db.select(db.mealPlanEntries).get();
    final MealPlanEntry entry = PlanMapper.entryToDomain(rows.single);
    expect(entry.refId, 'yogurt');
    expect(entry.isLogged, isTrue);
    expect(
      entry.macroSnapshot!.macros.kcal,
      9,
      reason: 'One of the serving that was on screen when it was pinned.',
    );
  });

  testWidgets('the pinned row shows the portion it would actually log', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[yogurt()],
      pinnedFoods: <PinnedFood>[
        PinnedFood(
          foodId: 'yogurt',
          servingOptionId: 'serving-pot',
          amount: 2,
          updatedAt: DateTime.utc(2026, 12, 11),
        ),
      ],
    );
    await openLogSheet(tester);

    expect(find.text('2 × 170 g pot'), findsOneWidget);
    expect(
      find.textContaining('·'),
      findsNothing,
      reason: 'The heading says "Pinned"; the row carries one fact (N10).',
    );
  });

  testWidgets('a pin whose serving was deleted falls back visibly', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[yogurt(potRemoved: true)],
      pinnedFoods: <PinnedFood>[
        PinnedFood(
          foodId: 'yogurt',
          servingOptionId: 'serving-pot',
          amount: 2,
          updatedAt: DateTime.utc(2026, 12, 11),
        ),
      ],
    );
    await openLogSheet(tester);

    // `upsert_food` rewrites every serving row on each save, so this is the
    // expected case rather than an edge one. The row must not claim the
    // portion it can no longer log.
    expect(find.text('2 × 170 g pot'), findsNothing);
    expect(find.text('2 servings'), findsOneWidget);
  });

  testWidgets('a pin to a deleted food shows no row at all', (
    WidgetTester tester,
  ) async {
    // Foods are soft-deleted (non-negotiable 3), so the local foreign key
    // never fires and the pin outlives the deletion. The row has to go
    // anyway: one that cannot be logged is worse than no row.
    await pumpHearthApp(
      tester,
      foods: <Food>[
        Food(
          id: 'yogurt',
          name: 'Skyr',
          source: FoodSource.manual,
          servingOptions: <ServingOption>[spoon],
          isDeleted: true,
        ),
      ],
      pinnedFoods: <PinnedFood>[
        PinnedFood(foodId: 'yogurt', updatedAt: DateTime.utc(2026, 12, 11)),
      ],
    );
    await openLogSheet(tester);

    expect(find.text('Pinned'), findsNothing);
  });

  testWidgets('unpinning offers Undo and restores the portion', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[yogurt()],
      pinnedFoods: <PinnedFood>[
        PinnedFood(
          foodId: 'yogurt',
          servingOptionId: 'serving-pot',
          amount: 1.5,
          updatedAt: DateTime.utc(2026, 12, 11),
        ),
      ],
    );
    await openLogSheet(tester);

    await tester.tap(find.byTooltip('Unpin Skyr, keeping the food'));
    await pumpFrames(tester, frames: 12);
    // Fractions, which spec §5.6 keeps: 1.5 reads as "1 1/2".
    expect(find.text('1 1/2 × 170 g pot'), findsNothing);
    expect(
      find.textContaining('unpinned'),
      findsOneWidget,
      reason: 'In the row, not a snackbar: a modal sheet hides snackbars.',
    );
    expect(
      find.textContaining('still in your library'),
      findsOneWidget,
      reason: 'Unpinning is not an act on the food (N13).',
    );

    await tester.tap(find.byTooltip('Pin Skyr again'));
    await pumpFrames(tester, frames: 12);
    expect(
      find.text('1 1/2 × 170 g pot'),
      findsOneWidget,
      reason: 'Undo restores the portion, not just the pin.',
    );
  });

  testWidgets('unpinning does not touch the food or any household rule', (
    WidgetTester tester,
  ) async {
    final db = await pumpHearthApp(
      tester,
      foods: <Food>[yogurt()],
      pinnedFoods: <PinnedFood>[
        PinnedFood(foodId: 'yogurt', updatedAt: DateTime.utc(2026, 12, 11)),
      ],
    );
    await openLogSheet(tester);

    await tester.tap(find.byTooltip('Unpin Skyr, keeping the food'));
    await pumpFrames(tester, frames: 12);

    final foods = await db.select(db.foods).get();
    expect(foods, hasLength(1));
    expect(
      foods.single.isDeleted,
      isFalse,
      reason: 'N13 keeps a personal pin apart from any act on the food.',
    );
    expect(
      foods.single.isDefault,
      isFalse,
      reason: 'And apart from the household ingredient default.',
    );
  });

  testWidgets('a pin is one person\'s, not the household\'s', (
    WidgetTester tester,
  ) async {
    final db = await pumpHearthApp(
      tester,
      foods: <Food>[yogurt()],
      pinnedFoods: <PinnedFood>[
        PinnedFood(foodId: 'yogurt', updatedAt: DateTime.utc(2026, 12, 11)),
      ],
    );
    await openLogSheet(tester);
    expect(find.text('Pinned'), findsOneWidget);

    final rows = await db.select(db.pinnedFoods).get();
    expect(rows, hasLength(1));
    expect(
      rows.single.userId,
      isNotEmpty,
      reason: 'Keyed by user, so a partner\'s sheet cannot show it.',
    );
  });
}
