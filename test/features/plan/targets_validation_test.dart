import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/widgets/error_summary.dart';
import 'package:hearth/domain/planning/meal_plan.dart';

import '../../support/app_harness.dart';

/// A refused save says which field, and where (review N07).
///
/// The sheet validated, found a problem and set one sentence — "Enter a
/// number of zero or more for each target" — below the fields, which on a
/// phone is below the fold. The person is left pressing a Save that appears
/// to do nothing while the explanation sits off screen, and the message
/// names no field, so finding the offending one is their job.
///
/// `FormErrorSummary` is the app's answer to exactly this (F01), and it was
/// already in the two editors. This puts it where targets are set.
void main() {
  Future<void> openTargets(WidgetTester tester, {double textScale = 1}) async {
    await pumpHearthApp(
      tester,
      size: const Size(390, 844),
      textScale: textScale,
      // Straight to the day, rather than a tab tap whose route transition
      // leaves a barrier over the first frames.
      launchTarget: LaunchTarget.today,
      entries: const <MealPlanEntry>[],
    );
    await pumpFrames(tester, frames: 8);
    // The day's own targets action, whatever it currently reads — "Set
    // targets" with none, "This week's targets · Change" with some.
    // No targets are seeded, so the day's door to them says so.
    //
    // The button, not its Text: an earlier version tapped the Text and I
    // recorded that the button was not hit-testable at its centre. It is.
    // The failure was that it sits below the fold until `ensureVisible`,
    // which is the line below rather than anything about the widget.
    final Finder action = find.widgetWithText(TextButton, 'Set targets');
    await tester.ensureVisible(action);
    await pumpFrames(tester, frames: 2);
    await tester.tap(action);
    await pumpFrames(tester, frames: 20);
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    // The sheet has its own scrollable; `reach` sweeps the day's list
    // behind it, so bring the field in through the sheet instead.
    final Finder field = find.byKey(ValueKey<String>('target-$label'));
    await tester.ensureVisible(field);
    await pumpFrames(tester, frames: 4);
    await tester.enterText(field, text);
    await pumpFrames(tester, frames: 4);
  }

  testWidgets('a negative target names the field it is in', (
    WidgetTester tester,
  ) async {
    await openTargets(tester);
    await type(tester, 'Protein', '-5');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    expect(find.byType(FormErrorSummary), findsOneWidget);
    expect(find.textContaining('Protein'), findsWidgets);
  });

  testWidgets('and the number stays where it was typed', (
    WidgetTester tester,
  ) async {
    await openTargets(tester);
    await type(tester, 'Protein', '-5');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    final Finder field = find.byKey(const ValueKey<String>('target-Protein'));
    await tester.ensureVisible(field);
    expect(
      tester.widget<TextField>(field).controller?.text,
      '-5',
      reason: 'a refused save that clears the form makes you type it again',
    );
  });

  testWidgets('a word where a number goes is refused by name', (
    WidgetTester tester,
  ) async {
    await openTargets(tester);
    await type(tester, 'Carbs', 'lots');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    expect(find.byType(FormErrorSummary), findsOneWidget);
    expect(find.textContaining('Carbs'), findsWidgets);
  });

  testWidgets('the summary is above the fields, not below them', (
    WidgetTester tester,
  ) async {
    await openTargets(tester);
    await type(tester, 'Protein', '-5');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    final double summary = tester.getRect(find.byType(FormErrorSummary)).top;
    final double firstField = tester
        .getRect(find.byKey(const ValueKey<String>('target-kcal')))
        .top;
    expect(
      summary,
      lessThan(firstField),
      reason: 'an explanation below the fold explains nothing',
    );
  });

  testWidgets('a blank optional nutrient is not a problem', (
    WidgetTester tester,
  ) async {
    // Leaving fiber blank means the Daily Value, which is the documented
    // behaviour and must not become an error.
    await openTargets(tester);
    await type(tester, 'Fiber g', '');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    expect(find.byType(FormErrorSummary), findsNothing);
  });

  testWidgets('NaN is a word, not a number', (WidgetTester tester) async {
    // `double.tryParse('NaN')` returns a double rather than null, so a
    // check written only against null lets it through — and a target of
    // NaN compares false against everything, which is a day whose bar
    // never fills and never says why.
    await openTargets(tester);
    await type(tester, 'kcal', 'NaN');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    expect(find.byType(FormErrorSummary), findsOneWidget);
    expect(find.textContaining('kcal needs a number'), findsWidgets);
  });

  testWidgets('and so is an infinity', (WidgetTester tester) async {
    await openTargets(tester);
    await type(tester, 'Fat', 'Infinity');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    expect(find.textContaining('Fat needs a number'), findsWidgets);
  });

  testWidgets('two bad fields are both reported', (WidgetTester tester) async {
    await openTargets(tester);
    await type(tester, 'Protein', '-5');
    await type(tester, 'Carbs', 'lots');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);

    expect(find.textContaining('Check 2 items'), findsOneWidget);
  });

  testWidgets('and editing a field clears the refusal', (
    WidgetTester tester,
  ) async {
    await openTargets(tester);
    await type(tester, 'Protein', '-5');

    final Finder save = find.widgetWithText(FilledButton, 'Save targets');
    await tester.ensureVisible(save);
    await pumpFrames(tester, frames: 2);
    await tester.tap(save);
    await pumpFrames(tester, frames: 12);
    expect(find.byType(FormErrorSummary), findsOneWidget);

    await type(tester, 'Protein', '120');
    expect(
      find.byType(FormErrorSummary),
      findsNothing,
      reason: 'a complaint about what you have just changed is noise',
    );
  });

  group('leaving', () {
    testWidgets('a sheet nobody typed in closes on the first tap', (
      WidgetTester tester,
    ) async {
      // `_dirty` was already tracked here, for whether the ongoing
      // boundary may be stopped. It just was not consulted on the way out
      // (review N07, defect F01). Asking every time would teach people to
      // press Discard without reading it.
      await openTargets(tester);

      final Finder cancel = find.text('Cancel');
      await tester.ensureVisible(cancel);
      await pumpFrames(tester, frames: 2);
      await tester.tap(cancel);
      await pumpFrames(tester, frames: 20);

      expect(find.textContaining('Discard'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Save targets'),
        findsNothing,
        reason: 'the sheet closed',
      );
    });

    testWidgets('but seven typed targets are asked about', (
      WidgetTester tester,
    ) async {
      await openTargets(tester);
      await type(tester, 'kcal', '2200');

      final Finder cancel = find.text('Cancel');
      await tester.ensureVisible(cancel);
      await pumpFrames(tester, frames: 2);
      await tester.tap(cancel);
      await pumpFrames(tester, frames: 20);

      expect(find.text('Discard these targets?'), findsOneWidget);
    });

    testWidgets('and keep editing leaves the number where it was typed', (
      WidgetTester tester,
    ) async {
      await openTargets(tester);
      await type(tester, 'kcal', '2200');

      final Finder cancel = find.text('Cancel');
      await tester.ensureVisible(cancel);
      await pumpFrames(tester, frames: 2);
      await tester.tap(cancel);
      await pumpFrames(tester, frames: 20);
      await tester.tap(find.text('Keep editing'));
      await pumpFrames(tester, frames: 20);

      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('target-kcal')),
            )
            .controller
            ?.text,
        '2200',
      );
    });
  });
}
