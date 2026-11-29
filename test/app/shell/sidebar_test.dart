import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/destinations.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/theme/hearth_colors.dart';

import '../../support/app_harness.dart';

/// Board B's sidebar: a tan ground with a salmon row on it.
///
/// Two colours that had to move together. `surfaceSunken` was measured off
/// this sidebar when the foundation was rebuilt, and the sidebar then went
/// on being drawn in `surface` while that tan was spent on its selected row
/// — so the highlight was the ground's own colour one layer up, and the row
/// read as the sidebar having swallowed it. Change either alone and the
/// selected row either stays wrong or disappears entirely.
void main() {
  const Size desktop = Size(1280, 900);

  Finder rowAt(String path) => find.byKey(ValueKey<String>('sidebar-$path'));

  Color? fillOf(WidgetTester tester, String path) {
    final Finder material = find.descendant(
      of: rowAt(path),
      matching: find.byType(Material),
    );
    for (final Element e in material.evaluate()) {
      final Color? c = (e.widget as Material).color;
      if (c != null && c != Colors.transparent) return c;
    }
    return null;
  }

  testWidgets('the sidebar sits on the tan it was measured from', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      launchTarget: LaunchTarget.today,
      size: desktop,
    );
    await pumpFrames(tester);

    final HearthColors c = HearthColors.light();
    final Finder pane = find
        .ancestor(of: rowAt('/plan'), matching: find.byType(Container))
        .last;
    final Container box = tester.widget(pane);
    expect(
      box.color,
      c.surfaceSunken,
      reason: 'board B paints this pane the tan, not paper',
    );
  });

  testWidgets('and the room you are in is the salmon, not that tan', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      launchTarget: LaunchTarget.today,
      size: desktop,
    );
    await pumpFrames(tester);

    final HearthColors c = HearthColors.light();
    expect(fillOf(tester, '/plan'), c.sidebarSelected);
    // The regression: it used to be the ground's own colour, so once the
    // ground moved the row would have vanished altogether.
    expect(fillOf(tester, '/plan'), isNot(c.surfaceSunken));
    for (final String other in <String>['/recipes', '/shopping', '/foods']) {
      expect(fillOf(tester, other), isNull);
    }
  });

  testWidgets('its icon is dark, because the accent on it is 3.7 to 1', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      launchTarget: LaunchTarget.today,
      size: desktop,
    );
    await pumpFrames(tester);

    final HearthColors c = HearthColors.light();
    final Icon icon = tester.widget(
      find.descendant(of: rowAt('/plan'), matching: find.byType(Icon)),
    );
    expect(
      icon.color,
      c.textPrimary,
      reason:
          'the accent on sidebarSelected is under AA, and board B '
          'draws this dark anyway',
    );
  });

  testWidgets('every room in the sidebar is named and reachable', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pumpHearthApp(
      tester,
      launchTarget: LaunchTarget.today,
      size: desktop,
    );
    await pumpFrames(tester);

    for (final AppDestination d in foodDestinations) {
      expect(rowAt(d.path), findsOneWidget);
      expect(tester.getSemantics(rowAt(d.path)).label, d.semanticLabel);
    }
    handle.dispose();
  });
}
