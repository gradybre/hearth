import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// Removing a meal from the portion editor is as undoable as swiping it
/// away (review N04).
///
/// A swipe offers Undo and restores the same row — the same id, portion,
/// slot, frozen numbers and the moment it was eaten. The Remove inside the
/// portion editor took the same meal away and offered nothing, so one of
/// the two routes to the same destruction was recoverable and the other was
/// not. Which one you took is not something anybody chooses deliberately.
void main() {
  const Macros perServing = Macros(kcal: 100, proteinG: 17, carbG: 6, fatG: 0);

  Food yogurt() => aFood(
    'Greek yogurt',
    id: 'food-yogurt',
    servingOptions: <ServingOption>[
      aServing(
        id: 'pot-170',
        amount: 170,
        unit: Units.gram,
        macros: perServing,
      ),
    ],
  );

  MealPlanEntry eaten() =>
      const MealPlanEntry(
        id: 'entry-1',
        dayId: 'day-1',
        slot: MealSlot.breakfast,
        refType: PlanRefType.food,
        refId: 'food-yogurt',
        servings: 2,
        servingOptionId: 'pot-170',
      ).log(
        liveMacros: perServing,
        at: DateTime.utc(2026, 8, 31, 9),
        label: 'Greek yogurt',
        coverage: const NutrientCoverage.notRecorded(),
      );

  Future<HearthDatabase> openEditor(WidgetTester tester) async {
    final HearthDatabase db = await pumpHearthApp(
      tester,
      size: const Size(390, 1400),
      launchTarget: LaunchTarget.today,
      foods: <Food>[yogurt()],
      entries: <MealPlanEntry>[eaten()],
    );
    await pumpFrames(tester, frames: 8);

    // The row's own visible way in, then the portion editor.
    await tester.tap(find.byTooltip('Edit Greek yogurt'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Edit portion'));
    await pumpFrames(tester, frames: 16);
    return db;
  }

  Future<void> remove(WidgetTester tester) async {
    final Finder action = find.text('Remove');
    await tester.ensureVisible(action.first);
    await pumpFrames(tester, frames: 2);
    await tester.tap(action.first);
    await pumpFrames(tester, frames: 16);
  }

  testWidgets('removing offers Undo', (WidgetTester tester) async {
    await openEditor(tester);
    await remove(tester);

    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('and Undo gives back the same row, not a copy', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await openEditor(tester);
    await remove(tester);

    expect(await db.select(db.mealPlanEntries).get(), isEmpty);

    await tester.tap(find.text('Undo'));
    await pumpFrames(tester, frames: 16);

    final List<MealPlanEntryRow> back = await db
        .select(db.mealPlanEntries)
        .get();
    expect(back, hasLength(1));
    expect(back.single.id, 'entry-1', reason: 'the same row, not a new one');
    expect(back.single.servings, 2);
    expect(back.single.servingOptionId, 'pot-170');
    expect(
      back.single.isLogged,
      isTrue,
      reason: 'it was eaten, and undoing a removal does not unfeed anybody',
    );
  });

  testWidgets('the frozen numbers come back unmultiplied', (
    WidgetTester tester,
  ) async {
    // `restore`, not `add`: a logged snapshot is already multiplied by the
    // portion, and re-scaling it put two servings of a 100 kcal meal back
    // as 400. The swipe route learned this; this one must not relearn it.
    final HearthDatabase db = await openEditor(tester);
    final MealPlanEntryRow before =
        (await db.select(db.mealPlanEntries).get()).single;

    await remove(tester);
    await tester.tap(find.text('Undo'));
    await pumpFrames(tester, frames: 16);

    final MealPlanEntryRow after =
        (await db.select(db.mealPlanEntries).get()).single;
    expect(after.macroSnapshot, before.macroSnapshot);
    expect(after.loggedAt, before.loggedAt);
  });

  testWidgets('the row menu removes with the same Undo', (
    WidgetTester tester,
  ) async {
    // The third route to the same destruction. The swipe had Undo, these
    // two did not, and which route somebody happened to take is not a
    // decision about how much they meant it.
    final HearthDatabase db = await pumpHearthApp(
      tester,
      size: const Size(390, 1400),
      launchTarget: LaunchTarget.today,
      foods: <Food>[yogurt()],
      entries: <MealPlanEntry>[eaten()],
    );
    await pumpFrames(tester, frames: 8);

    await tester.tap(find.byTooltip('Edit Greek yogurt'));
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text('Remove from this day'));
    await pumpFrames(tester, frames: 16);

    expect(await db.select(db.mealPlanEntries).get(), isEmpty);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await pumpFrames(tester, frames: 16);

    final List<MealPlanEntryRow> back = await db
        .select(db.mealPlanEntries)
        .get();
    expect(back, hasLength(1));
    expect(back.single.id, 'entry-1');
    expect(back.single.isLogged, isTrue);
  });
}
