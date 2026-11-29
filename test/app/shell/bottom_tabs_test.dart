import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hearth/app/shell/destinations.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/theme/hearth_colors.dart';
import 'package:hearth/app/theme/hearth_spacing.dart';

import '../../support/app_harness.dart';

/// The bar board C2 draws.
///
/// Material's `NavigationBar` could not draw it: its indicator sits behind
/// the icon alone, and the board's is one rounded rect around the icon and
/// its label. It also clamps its labels to 1.3x text internally, which caps
/// dynamic type — so the bar is Hearth's own, and these are the things the
/// framework used to be trusted for.
void main() {
  Finder tabAt(String path) => find.byKey(ValueKey<String>('tab-$path'));

  Finder fillOf(String path) =>
      find.descendant(of: tabAt(path), matching: find.byType(DecoratedBox));

  Color? paintedFill(WidgetTester tester, String path) {
    for (final Element e in fillOf(path).evaluate()) {
      final BoxDecoration d =
          (e.widget as DecoratedBox).decoration as BoxDecoration;
      if (d.color != null && d.color != Colors.transparent) return d.color;
    }
    return null;
  }

  testWidgets('the tab you are in carries the board tan, and only it', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester, launchTarget: LaunchTarget.today);
    await pumpFrames(tester);

    final HearthColors c = HearthColors.light();
    expect(
      paintedFill(tester, '/plan'),
      c.navSelected,
      reason: 'the open tab is the fill measured off board C2',
    );
    for (final String other in <String>['/recipes', '/shopping', '/foods']) {
      expect(
        paintedFill(tester, other),
        isNull,
        reason: '$other is not the tab you are in and must not be filled',
      );
    }
    // Never the fill on its own (§6.3). The accent is on the icon too, and
    // the row below says which one in words.
    expect(paintedFill(tester, '/plan'), isNot(c.accent));
  });

  testWidgets('every tab is a 44pt target and names itself', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpHearthApp(tester, launchTarget: LaunchTarget.today);
    await pumpFrames(tester);

    for (final AppDestination d in foodDestinations) {
      expect(
        tester.getSize(tabAt(d.path)).height,
        greaterThanOrEqualTo(HearthTouch.minTarget),
        reason: '${d.label} is under the 44pt floor §6.3 sets',
      );
      expect(
        tester.getSemantics(tabAt(d.path)).label,
        d.semanticLabel,
        reason: '${d.label} must say what it is, not just "button"',
      );
    }
    handle.dispose();
  });

  testWidgets('the bar is the 60 points it has always been', (
    WidgetTester tester,
  ) async {
    // Not a tidy-looking number: the bar is laid out against the body, so
    // every point it grows is a point the screen above it loses. Replacing
    // Material's bar quietly took four of them, and the shopping list's
    // "first thing to buy is above the fold" assertion — which had 1.3
    // points of slack — was what noticed.
    await pumpHearthApp(tester, launchTarget: LaunchTarget.today);
    await pumpFrames(tester);
    expect(tester.getSize(tabAt('/plan')).height, HearthTouch.kitchenTarget);
  });

  testWidgets('the labels stand down per section, by what fits', (
    WidgetTester tester,
  ) async {
    // The point of measuring rather than borrowing the app's generic reflow
    // threshold. House has two tabs, so each gets half a phone, and at twice
    // the text "Thermostat" still has room it does not need. The threshold
    // fires at 1.25x however many tabs are in the row, and would have thrown
    // both words away with most of the row empty.
    await pumpHearthApp(tester, launchTarget: LaunchTarget.home);
    await pumpFrames(tester);

    final GoRouter router = GoRouter.of(
      tester.element(find.byType(Scaffold).first),
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    router.go(houseDestinations.first.path);
    await pumpFrames(tester, frames: 10);
    expect(tester.takeException(), isNull);

    for (final AppDestination d in houseDestinations) {
      expect(
        find.descendant(of: tabAt(d.path), matching: find.text(d.label)),
        findsOneWidget,
        reason:
            '${d.label} fits half a phone at 2x and should still be printed',
      );
    }
  });

  testWidgets('and at three times the text the tabs are still reachable', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpHearthApp(tester, launchTarget: LaunchTarget.today, textScale: 3);
    await pumpFrames(tester);
    expect(tester.takeException(), isNull);

    for (final AppDestination d in foodDestinations) {
      // The word is gone — four of them want more than twice the row — but
      // the tab is not: it keeps its target and the name it is spoken by,
      // which is what "the layout gives way" has to mean for a tab bar.
      expect(
        find.descendant(of: tabAt(d.path), matching: find.text(d.label)),
        findsNothing,
        reason: 'four labels cannot fit a 390pt row at 3x',
      );
      expect(tabAt(d.path), findsOneWidget);
      expect(
        tester.getSize(tabAt(d.path)).height,
        greaterThanOrEqualTo(HearthTouch.minTarget),
      );
      expect(tester.getSemantics(tabAt(d.path)).label, d.semanticLabel);
    }
    handle.dispose();
  });
}
