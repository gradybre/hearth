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

/// Log food is on screen when the diary opens, at every text size (N09).
///
/// The day summary is three lines and a row of macros at ordinary text and
/// five or six lines of large type at three times it, and the action sat
/// underneath it either way. At 3× on a small phone that put the one control
/// this screen exists for roughly two hundred points below the fold — on the
/// screen the app is judged on, for the reader who can least afford to hunt
/// for it.
///
/// So above [A11y.reflowThreshold] the two swap places. Nothing is hidden and
/// nothing shrinks; the order puts the thing you came to do first at exactly
/// the sizes where there is no room for both. This asserts the promise rather
/// than the arrangement, so a different answer that keeps the action visible
/// would pass.
void main() {
  const Macros oats = Macros(kcal: 412, proteinG: 21, carbG: 63, fatG: 9);

  Future<void> openDiary(
    WidgetTester tester, {
    required Size size,
    required double scale,
    Brightness brightness = Brightness.light,
  }) async {
    await pumpHearthApp(
      tester,
      size: size,
      textScale: scale,
      brightness: brightness,
      foods: <Food>[
        aFood(
          'Oats with berries',
          id: 'oats',
          servingOptions: <ServingOption>[
            aServing(
              id: 'oats-serving',
              amount: 100,
              unit: Units.gram,
              macros: oats,
            ),
          ],
        ),
      ],
      entries: <MealPlanEntry>[
        const MealPlanEntry(
          id: 'e',
          dayId: 'day',
          slot: MealSlot.breakfast,
          refType: PlanRefType.food,
          refId: 'oats',
          servingOptionId: 'oats-serving',
          servings: 1,
        ).log(
          liveMacros: oats,
          at: DateTime.now(),
          label: 'Oats with berries',
          coverage: const NutrientCoverage.allComplete(),
        ),
      ],
    );
    await SweepTools(tester).tab('Diary');
    await pumpFrames(tester, frames: 8);
  }

  for (final ({String name, Size size}) phone in <({String name, Size size})>[
    (name: '390×844', size: const Size(390, 844)),
    (name: '320×568', size: const Size(320, 568)),
  ]) {
    for (final double scale in <double>[1.0, 1.4, 2.0, 3.0]) {
      testWidgets(
        'Log food is on screen at ${scale}x on a ${phone.name} phone',
        (WidgetTester tester) async {
          await openDiary(tester, size: phone.size, scale: scale);

          final Finder action = find.widgetWithText(FilledButton, 'Log food');
          expect(action, findsOneWidget);
          final Rect bounds = tester.getRect(action);
          expect(
            bounds.bottom,
            lessThanOrEqualTo(phone.size.height),
            reason:
                'the action is $bounds on a ${phone.size.height}-point '
                'screen — it cannot be the first thing you scroll for',
          );
          expect(
            action.hitTestable().evaluate(),
            isNotEmpty,
            reason: 'drawn, but not tappable where it is',
          );
        },
      );
    }
  }

  testWidgets('and the summary is still there, above or below it', (
    WidgetTester tester,
  ) async {
    // The swap must not become a way of dropping the summary. Both orders
    // carry the same things; only the order changes.
    for (final double scale in <double>[1.0, 3.0]) {
      await openDiary(tester, size: const Size(390, 1600), scale: scale);
      expect(find.textContaining('kcal'), findsWidgets);
      expect(
        find.widgetWithText(FilledButton, 'Log food'),
        findsOneWidget,
        reason: 'one action, not one per order',
      );
    }
  });

  testWidgets('the action leads only where the room runs out', (
    WidgetTester tester,
  ) async {
    // At ordinary text the summary comes first: the figure the action
    // changes should be the first thing read, where there is room for both.
    await openDiary(tester, size: const Size(390, 1600), scale: 1);
    final double summary = tester
        .getRect(find.textContaining('kcal').first)
        .top;
    final double action = tester
        .getRect(find.widgetWithText(FilledButton, 'Log food'))
        .top;
    expect(summary, lessThan(action));

    await openDiary(tester, size: const Size(390, 1600), scale: 2);
    final double bigSummary = tester
        .getRect(find.textContaining('kcal').first)
        .top;
    final double bigAction = tester
        .getRect(find.widgetWithText(FilledButton, 'Log food'))
        .top;
    expect(bigAction, lessThan(bigSummary));
  });
}
