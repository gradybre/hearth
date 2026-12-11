import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/plan/plan_date_header.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// A copy you can take back (review N05).
///
/// Copying a day can land four meals on four days at once. Putting that back
/// by hand is four navigations and however many swipes, so the operation
/// offers its own Undo — and the Undo removes those meals and only those: a
/// destination day that already had something on it keeps it.
void main() {
  Food yogurt() => aFood(
    'Greek yogurt',
    id: 'food-yogurt',
    servingOptions: <ServingOption>[
      aServing(
        id: 'pot-170',
        amount: 170,
        unit: Units.gram,
        macros: const Macros(kcal: 100, proteinG: 17),
      ),
    ],
  );

  Future<HearthDatabase> openDay(WidgetTester tester) async {
    final HearthDatabase db = await pumpHearthApp(
      tester,
      size: const Size(390, 1400),
      foods: <Food>[yogurt()],
      entries: <MealPlanEntry>[
        const MealPlanEntry(
          id: 'entry-1',
          dayId: 'day-1',
          slot: MealSlot.breakfast,
          refType: PlanRefType.food,
          refId: 'food-yogurt',
          servings: 1,
          servingOptionId: 'pot-170',
        ),
      ],
      startTab: 'Diary',
    );
    await pumpFrames(tester);
    return db;
  }

  Future<void> copyToTomorrow(WidgetTester tester) async {
    // Secondary day controls live in the date's own menu on a wide enough
    // row, and as a button beside it when the row has to wrap.
    final Finder glyph = find.byTooltip('Copy this day to other days');
    if (glyph.evaluate().isEmpty) {
      await tester.tap(find.byType(PlanDateHeader).hitTestable());
      await pumpFrames(tester, frames: 8);
      await tester.tap(find.text('Copy this day to other days').last);
    } else {
      await tester.tap(glyph);
    }
    await pumpFrames(tester, frames: 12);

    // The first offered day, whatever the picker's range turns out to be.
    // Selection carries an icon as well as a fill, so an unticked row is
    // where the days are.
    final Finder day = find.byIcon(Icons.check_box_outline_blank).first;
    await SweepTools(tester).reach(day);
    await pumpFrames(tester, frames: 6);

    await tester.tap(find.textContaining('Copy').last);
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('the confirmation offers Undo', (WidgetTester tester) async {
    await openDay(tester);
    await copyToTomorrow(tester);

    expect(find.text('Undo'), findsOneWidget);
    expect(find.textContaining('Copied'), findsOneWidget);
  });

  testWidgets('and taking it back empties the day it copied to', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await openDay(tester);
    await copyToTomorrow(tester);

    expect(
      await db.select(db.mealPlanEntries).get(),
      hasLength(2),
      reason: 'the source entry and its copy',
    );

    await tester.tap(find.text('Undo'));
    await pumpFrames(tester, frames: 12);

    final List<MealPlanEntryRow> left = await db
        .select(db.mealPlanEntries)
        .get();
    expect(left, hasLength(1));
    expect(
      left.single.id,
      'entry-1',
      reason: 'the source day is not what was undone',
    );
  });

  testWidgets('a double press copies once and keeps the screen', (
    WidgetTester tester,
  ) async {
    // A lock, not a regression test: the second press landing in the same
    // frame was expected to pop the day along with the sheet, and it does
    // not — the sheet's route is still topmost while it animates out, so
    // the second pop lands on it. The sheet refuses a second press anyway,
    // because the cost is two lines and the hazard is only absent by
    // timing. This test holds both halves of that: one copy, one screen.
    final HearthDatabase db = await openDay(tester);

    final Finder glyph = find.byTooltip('Copy this day to other days');
    if (glyph.evaluate().isEmpty) {
      await tester.tap(find.byType(PlanDateHeader).hitTestable());
      await pumpFrames(tester, frames: 8);
      await tester.tap(find.text('Copy this day to other days').last);
    } else {
      await tester.tap(glyph);
    }
    await pumpFrames(tester, frames: 12);

    final Finder day = find.byIcon(Icons.check_box_outline_blank).first;
    await SweepTools(tester).reach(day);
    await pumpFrames(tester, frames: 6);

    final Finder confirm = find.textContaining('Copy').last;
    await tester.tap(confirm, warnIfMissed: false);
    await tester.tap(confirm, warnIfMissed: false);
    await pumpFrames(tester, frames: 16);

    expect(
      await db.select(db.mealPlanEntries).get(),
      hasLength(2),
      reason: 'one copy, not two',
    );
    expect(
      find.byType(PlanDateHeader),
      findsOneWidget,
      reason: 'the second press must not pop the day as well as the sheet',
    );
  });
}
