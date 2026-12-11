import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/sync_controller.dart';
import 'package:hearth/data/sync/sync_engine.dart';
import 'package:hearth/domain/shopping/shopping_line.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';

/// Review N17: sync detail and stranded-write recovery live in Settings,
/// which is the right home for them and the wrong place to find out. A log
/// the other phone has not got looks exactly like one it has.
void main() {
  SyncStatus queued(int n) => SyncStatus.done(
    SyncResult(
      pushed: 0,
      failed: 0,
      stillQueued: n,
      stoppedBecauseOffline: true,
    ),
  );

  SyncStatus stopped({int stranded = 0, int failed = 0}) => SyncStatus.done(
    SyncResult(
      pushed: 0,
      failed: failed,
      stillQueued: stranded + failed,
      stranded: stranded,
    ),
  );

  Future<void> openDay(WidgetTester tester, SyncStatus? status) async {
    await pumpHearthApp(
      tester,
      syncStatus: status,
      launchTarget: LaunchTarget.today,
    );
    await pumpFrames(tester, frames: 8);
  }

  testWidgets('a healthy device says nothing at all', (
    WidgetTester tester,
  ) async {
    await openDay(tester, null);

    expect(find.textContaining('Saved on this device'), findsNothing);
    expect(find.textContaining('stopped trying'), findsNothing);
    expect(
      find.byIcon(Icons.sync_problem),
      findsNothing,
      reason: 'A banner on every screen is furniture people look past.',
    );
  });

  testWidgets('queued writes are quiet, and offer nothing to do', (
    WidgetTester tester,
  ) async {
    await openDay(tester, queued(3));

    expect(
      find.text('Saved on this device, 3 changes still to send'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('sync-trouble-details')),
      findsNothing,
      reason:
          'Nothing is wrong, so a button would make it look as if '
          'something were.',
    );
  });

  testWidgets('a stranded write is loud, and names the consequence', (
    WidgetTester tester,
  ) async {
    await openDay(tester, stopped(stranded: 2));

    expect(find.text('2 changes have stopped trying to send'), findsOneWidget);
    expect(
      find.textContaining('the other phone has not got them'),
      findsOneWidget,
      reason: 'The point is that the two devices are not in step.',
    );
    expect(find.byIcon(Icons.sync_problem), findsOneWidget);
  });

  testWidgets('and it routes to the screen that can retry it', (
    WidgetTester tester,
  ) async {
    await openDay(tester, stopped(stranded: 1));

    expect(find.text('1 change has stopped trying to send'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('sync-trouble-details')),
    );
    await pumpFrames(tester, frames: 16);

    expect(find.text('Report a problem'), findsWidgets);
  });

  testWidgets('a failed pull says the other phone may not be showing it', (
    WidgetTester tester,
  ) async {
    await openDay(tester, const SyncStatus.failed('no route to host'));

    expect(
      find.text('This device could not reach the household'),
      findsOneWidget,
    );
    expect(find.textContaining('may not be showing it yet'), findsOneWidget);
  });

  testWidgets('the shopping list says it too, for the same reason', (
    WidgetTester tester,
  ) async {
    // N17 names this case: the two devices must not appear to be sharing a
    // list while one of them is holding writes nobody will send.
    await pumpHearthApp(
      tester,
      syncStatus: stopped(stranded: 1),
      shoppingLines: <ShoppingLine>[
        ShoppingLine(
          key: 'Rice',
          name: 'Rice',
          planned: <Quantity>[Quantity.of(2, Units.item)],
        ),
      ],
    );
    await tester.tap(tabFor('/shopping'));
    await pumpFrames(tester, frames: 8);

    expect(find.text('1 change has stopped trying to send'), findsOneWidget);
  });

  testWidgets('and logging is never blocked by any of it', (
    WidgetTester tester,
  ) async {
    await openDay(tester, stopped(stranded: 4));

    // §7.1 is explicit: offline logging is never blocked. The notice is a
    // notice, not a gate.
    expect(find.byTooltip('Add to breakfast'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
