import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/sync_controller.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/widgets/sync_trouble_notice.dart';
import 'package:hearth/data/sync/sync_engine.dart';

import '../../support/fake_auth.dart';

/// A sync controller a test can move through states by hand.
class ScriptedSync extends FakeSyncController {
  ScriptedSync(this.initial);

  final SyncStatus initial;

  @override
  SyncStatus build() => initial;

  void emit(SyncStatus status) => state = status;
}

const SyncStatus offlineWithOneWaiting = SyncStatus.done(
  SyncResult(pushed: 0, failed: 0, stillQueued: 1, stoppedBecauseOffline: true),
);

Future<ScriptedSync> pumpNotice(WidgetTester tester, SyncStatus status) async {
  final ScriptedSync sync = ScriptedSync(status);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [syncControllerProvider.overrideWith(() => sync)],
      child: MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(body: SyncTroubleNotice(onOpenDetails: () {})),
      ),
    ),
  );
  return sync;
}

void main() {
  group('the sync notice holds still', () {
    testWidgets('a pass starting does not take the notice away', (
      WidgetTester tester,
    ) async {
      // The regression. Passes run on every write, resume and retry timer,
      // and `SyncStatus.syncing()` used to drop the last result — so the
      // notice vanished for each pass and came back after it, and the day
      // screen bounced up and down under it.
      final ScriptedSync sync = await pumpNotice(tester, offlineWithOneWaiting);
      expect(find.textContaining('1 change still to send'), findsOneWidget);

      sync.emit(const SyncStatus.syncing(previous: offlineWithOneWaiting));
      await tester.pump();
      expect(find.textContaining('1 change still to send'), findsOneWidget);

      sync.emit(offlineWithOneWaiting);
      await tester.pump();
      expect(find.textContaining('1 change still to send'), findsOneWidget);
    });

    testWidgets('a write the server turned down is not blamed on the network', (
      WidgetTester tester,
    ) async {
      // A refused write waits out its backoff before the next try. Nothing
      // is offline, and saying "when the connection is back" sent the user
      // looking for a fault in their wifi. Until it is given up on (when the
      // stopped notice speaks up) there is nothing for anyone to do.
      await pumpNotice(
        tester,
        const SyncStatus.done(SyncResult(pushed: 3, failed: 0, stillQueued: 1)),
      );
      expect(find.textContaining('connection'), findsNothing);
      expect(find.textContaining('still to send'), findsNothing);
    });

    testWidgets('a stopped write still speaks up, mid-pass included', (
      WidgetTester tester,
    ) async {
      const SyncStatus stranded = SyncStatus.done(
        SyncResult(pushed: 0, failed: 0, stillQueued: 1, stranded: 1),
      );
      final ScriptedSync sync = await pumpNotice(tester, stranded);
      expect(find.text('1 change has stopped trying to send'), findsOneWidget);

      sync.emit(const SyncStatus.syncing(previous: stranded));
      await tester.pump();
      expect(find.text('1 change has stopped trying to send'), findsOneWidget);
    });
  });
}
