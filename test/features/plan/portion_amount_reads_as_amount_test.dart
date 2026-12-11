import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import 'package:hearth/app/shell/launch_target.dart';

import '../../support/app_harness.dart';
import '../../support/swept_surfaces.dart';

/// Review N11: the portion field read "Portion" with "1" in it, and the
/// "170 g" sat somewhere else — leaving the reader to work out that the one
/// meant one of those. An amount and its unit belong in one phrase.
void main() {
  final ServingOption pot = ServingOption(
    id: 'pot',
    label: '170 g pot',
    amount: Quantity.of(170, Units.gram),
    macros: const Macros(kcal: 100, proteinG: 10),
  );
  final Food yogurt = Food(
    id: 'yogurt',
    name: 'Skyr',
    source: FoodSource.manual,
    servingOptions: <ServingOption>[pot],
  );

  /// Opens the portion field.
  ///
  /// No tab tap: a 320-point phone at three times the text does not render
  /// the nav label, so the app is launched on the diary instead.
  /// Opens the portion field.
  ///
  /// No tab tap, and everything reached by sweeping: a 320-point phone at
  /// three times the text renders neither the nav label nor the Add button
  /// without scrolling to them.
  Future<void> openPortion(WidgetTester tester) async {
    final SweepTools sweep = SweepTools(tester);
    await sweep.reach(find.byTooltip('Add to breakfast'));
    // Inside the sheet, which SweepTools does not reach: it sweeps the
    // screen behind the modal. The sheet's own list has to be dragged, and
    // a ListView builds lazily, so the food is not there until it is.
    final Finder food = find.text('Skyr');
    for (int i = 0; i < 12 && food.evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(ListView).last,
        const Offset(0, -220),
        warnIfMissed: false,
      );
      await pumpFrames(tester);
    }
    await tester.tap(food.last);
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('the unit sits beside the number, not somewhere else', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[yogurt],
      launchTarget: LaunchTarget.today,
    );
    await openPortion(tester);

    expect(
      find.text('Amount'),
      findsOneWidget,
      reason: '"Portion" named the concept and left the unit to the reader.',
    );
    expect(
      find.text('Portion'),
      findsNothing,
      reason: 'The generic word is gone from the field.',
    );

    // The unit's own words, in the same row as the field.
    final Finder unit = find.text('170 g pot');
    expect(unit, findsWidgets);
    final Finder row = find.ancestor(
      of: find.byType(TextField).last,
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: row.first, matching: unit),
      findsOneWidget,
      reason: 'One phrase: the number and what it counts.',
    );
  });

  testWidgets('the pair survives three times the text on a small phone', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[yogurt],
      size: const Size(320, 568),
      textScale: 3,
      launchTarget: LaunchTarget.today,
    );
    await openPortion(tester);

    // The label stacks above at this size; the unit stays with the number.
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('170 g pot'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
