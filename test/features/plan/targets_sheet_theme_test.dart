import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/theme/hearth_colors.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/domain/planning/meal_plan.dart';

import '../../support/app_harness.dart';

/// A sheet is a screen, not part of the card it was opened from (N10).
///
/// The targets action sits inside the day's [InkCard], which swaps the
/// theme for its subtree — deliberately, and that is the whole mechanism
/// by which one dark card works in both modes. `showModalBottomSheet`
/// then *captures* the inherited themes of the launching context, by
/// design, so Flutter's helpfulness and the card's mechanism combine to
/// draw the entire targets sheet in ink colours on a light-mode phone.
///
/// Neither piece is wrong on its own, which is why this survived: the card
/// is right, the capture is right, and the sheet is dark.
void main() {
  Future<void> openTargets(WidgetTester tester) async {
    await pumpHearthApp(
      tester,
      size: const Size(390, 844),
      launchTarget: LaunchTarget.today,
      entries: const <MealPlanEntry>[],
    );
    await pumpFrames(tester, frames: 8);
    final Finder action = find.widgetWithText(TextButton, 'Set targets');
    await tester.ensureVisible(action);
    await pumpFrames(tester, frames: 2);
    await tester.tap(action);
    await pumpFrames(tester, frames: 20);
  }

  testWidgets('the targets sheet is paper in light mode, not ink', (
    WidgetTester tester,
  ) async {
    await openTargets(tester);

    final Finder sheet = find.byKey(
      const ValueKey<String>('macro-targets-editor'),
    );
    expect(sheet, findsOneWidget);

    final HearthColors shown = tester.element(sheet).colors;
    expect(
      shown.background,
      HearthColors.light().background,
      reason: 'the sheet took the card’s ink theme through the modal',
    );
    expect(shown.background, isNot(HearthColors.ink().background));
  });

  testWidgets('and its text is the ink of paper, not of a dark card', (
    WidgetTester tester,
  ) async {
    // Background alone is not the test: a sheet that fixed only its own
    // Material colour would pass that and still draw pale-on-pale text.
    await openTargets(tester);

    final HearthColors shown = tester
        .element(find.byKey(const ValueKey<String>('macro-targets-editor')))
        .colors;
    expect(shown.textPrimary, HearthColors.light().textPrimary);
  });
}
