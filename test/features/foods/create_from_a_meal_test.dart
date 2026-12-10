import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/week.dart';
import 'package:hearth/features/plan/logging_intent.dart';

import '../../support/app_harness.dart';

/// A food created for a meal ends up in that meal (spec §5.2, S01–S05).
///
/// Before this, the food editor saved a food and popped a bare id. The day,
/// the slot and plan-vs-log survived only because whatever pushed it happened
/// to still be mounted — and anything that re-derived them at the far end
/// would have recovered *today's*, so a breakfast added for last Tuesday
/// would quietly have become this morning's. That is the failure
/// `LoggingIntent` was written for on the restaurant path; this extends the
/// same contract rather than inventing a second one.
void main() {
  final DateTime lastTuesday = addDays(dayKey(DateTime.now()), -8);

  Future<void> pushNewFood(
    WidgetTester tester, {
    required LoggingIntent intent,
  }) async {
    final BuildContext context = tester.element(find.byType(Scaffold).first);
    unawaited(GoRouter.of(context).push('/food/new', extra: intent));
    await pumpFrames(tester, frames: 14);
  }

  Future<void> fillAndSave(WidgetTester tester, String name) async {
    await tester.enterText(find.byType(TextField).first, name);
    await pumpFrames(tester);
    await tester.enterText(
      find
          .descendant(
            of: find
                .ancestor(
                  of: find.text('Amount'),
                  matching: find.byType(Column),
                )
                .first,
            matching: find.byType(TextField),
          )
          .first,
      '100',
    );
    await pumpFrames(tester);
    await tester.enterText(
      find
          .descendant(
            of: find
                .ancestor(of: find.text('kcal'), matching: find.byType(Column))
                .first,
            matching: find.byType(TextField),
          )
          .first,
      '120',
    );
    await pumpFrames(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await pumpFrames(tester, frames: 24);
  }

  testWidgets('the portion is chosen without leaving the meal', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await pushNewFood(
      tester,
      intent: LoggingIntent.forMeal(
        date: dayKey(DateTime.now()),
        slot: MealSlot.breakfast,
      ),
    );
    await fillAndSave(tester, 'Greek yogurt');

    // The portion step for the food just saved — not the search view with
    // the food somewhere in it, and not a library screen to go and find it
    // on. The sheet names the food, the meal and the day it is about.
    expect(find.text('Greek yogurt'), findsWidgets);
    expect(find.text('Breakfast · Today'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Log it'), findsOneWidget);
    // Written, and only the food so far: no meal until the portion is
    // confirmed (CLAUDE.md rule 4).
    expect(await db.select(db.foods).get(), hasLength(1));
    expect(await db.select(db.mealPlanEntries).get(), isEmpty);
  });

  testWidgets('and lands in the day the intent carried, not today', (
    WidgetTester tester,
  ) async {
    // The whole reason the intent travels. A breakfast added for last Tuesday
    // must not become this morning's.
    final HearthDatabase db = await pumpHearthApp(tester);
    await pushNewFood(
      tester,
      intent: LoggingIntent.forMeal(date: lastTuesday, slot: MealSlot.dinner),
    );
    await fillAndSave(tester, 'Greek yogurt');

    await tester.tap(find.widgetWithText(FilledButton, 'Log it'));
    await pumpFrames(tester, frames: 24);

    final List<MealPlanEntryRow> entries = await db
        .select(db.mealPlanEntries)
        .get();
    expect(entries, hasLength(1));
    expect(entries.single.mealSlot, MealSlot.dinner.name);
    final List<MealPlanDayRow> days = await db.select(db.mealPlanDays).get();
    expect(days.single.day, lastTuesday);
  });

  testWidgets('a future day is planned rather than logged', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    await pushNewFood(
      tester,
      intent: LoggingIntent.forMeal(
        date: addDays(dayKey(DateTime.now()), 3),
        slot: MealSlot.lunch,
      ),
    );
    await fillAndSave(tester, 'Greek yogurt');

    // A day ahead is a plan, and the intent carried that too: the primary
    // action says so rather than logging a meal nobody has eaten.
    expect(find.widgetWithText(FilledButton, 'Add to plan'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Log it'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Add to plan'));
    await pumpFrames(tester, frames: 24);

    final List<MealPlanEntryRow> entries = await db
        .select(db.mealPlanEntries)
        .get();
    expect(entries.single.isLogged, isFalse);
  });

  testWidgets('cancelling the portion keeps the food and writes no meal', (
    WidgetTester tester,
  ) async {
    // The right pair of outcomes: the food was reviewed, the portion was not.
    final HearthDatabase db = await pumpHearthApp(tester);
    await pushNewFood(
      tester,
      intent: LoggingIntent.forMeal(
        date: dayKey(DateTime.now()),
        slot: MealSlot.breakfast,
      ),
    );
    await fillAndSave(tester, 'Greek yogurt');

    await tester.tapAt(const Offset(200, 30));
    await pumpFrames(tester, frames: 24);

    expect(await db.select(db.foods).get(), hasLength(1));
    expect(await db.select(db.mealPlanEntries).get(), isEmpty);
  });

  testWidgets('with no intent the editor pops as it always did', (
    WidgetTester tester,
  ) async {
    final HearthDatabase db = await pumpHearthApp(tester);
    final BuildContext context = tester.element(find.byType(Scaffold).first);
    unawaited(GoRouter.of(context).push('/food/new'));
    await pumpFrames(tester, frames: 14);
    await fillAndSave(tester, 'Greek yogurt');

    // No portion step: the editor pops with the id, for whoever pushed it.
    expect(find.widgetWithText(FilledButton, 'Log it'), findsNothing);
    expect(await db.select(db.foods).get(), hasLength(1));
    expect(await db.select(db.mealPlanEntries).get(), isEmpty);
  });
}
