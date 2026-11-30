import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/app/sync_controller.dart';
import 'package:hearth/app/theme/hearth_spacing.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/core/build_info.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/features/account/problem_report.dart';
import 'package:hearth/features/account/report_problem_screen.dart';
import 'package:hearth/features/account/settings_kit.dart';
import 'package:hearth/features/account/settings_screen.dart';

import '../../support/fake_auth.dart';

/// The only channel there is (§12.3).
///
/// Hearth goes onto two phones directly: no TestFlight, no crash reporter,
/// no record anywhere of which build is on which handset. What one person
/// knows about the other's problem is the sentence they were told, and the
/// sentence is "it did something weird". These tests are about the half of
/// a bug report that the app can supply and a person cannot — and, just as
/// hard, about the half it must never supply.
void main() {
  /// A report with every optional thing switched off, so a test that is
  /// about one field says so by changing one field.
  ProblemReport aReport({
    DateTime? lastFullSync,
    bool lastFullSyncKnown = true,
    int queued = 0,
    int stranded = 0,
    bool isSyncing = false,
    bool lastAttemptFailed = false,
    String commitSha = '',
  }) => ProblemReport(
    lastFullSync: lastFullSync,
    lastFullSyncKnown: lastFullSyncKnown,
    queued: queued,
    stranded: stranded,
    isSyncing: isSyncing,
    lastAttemptFailed: lastAttemptFailed,
    commitSha: commitSha,
  );

  group('what the report says', () {
    test('it names the build, the schema and the export format', () {
      // All three, because they come apart. A build that failed to migrate
      // is the same app on an older schema, and that is precisely the state
      // somebody would be reporting.
      final String text = aReport().text;

      expect(text, contains('Hearth ${BuildInfo.appVersion}'));
      expect(text, contains('data ${BuildInfo.schemaVersion}'));
      expect(text, contains('export ${BuildInfo.exportFormatVersion}'));
    });

    test('it says which commit, when the build stamped one in', () {
      expect(aReport(commitSha: 'a1b2c3d').text, contains('build a1b2c3d'));
    });

    test('shortened the same way the diagnostics line shortens it', () {
      // One decision about how much of a hash to show, in one place. Two
      // screens deciding it separately is two screens that will one day
      // name different builds for the same phone.
      expect(
        aReport(commitSha: 'b8be3da1f2c3d4e5a6b7c8d9e0f1a2b3c4d5e6f7').text,
        contains('build b8be3da'),
      );
    });

    test('and says it was not stamped rather than inventing one', () {
      // `flutter run` from a working copy has no commit worth claiming. The
      // gap has to read as a gap: a plausible-looking SHA that belongs to no
      // build sends whoever is reading this to the wrong diff.
      final String text = aReport().text;

      expect(text, contains('build not stamped'));
      expect(text, isNot(contains('build \n')));
    });

    test('it says how long since the last full sync', () {
      final String text = aReport(
        lastFullSync: DateTime.now().toUtc().subtract(const Duration(hours: 3)),
      ).text;

      expect(text, contains('Last full sync: 3 hours ago'));
    });

    test('never is never, and is said so', () {
      expect(aReport().text, contains('Last full sync: never on this device'));
    });

    test('but an answer still being read is neither', () {
      // The lie the sync panel already refuses to tell: a device that syncs
      // hourly reporting "never" because the checkpoint had not come back
      // from disk by the time somebody tapped Copy.
      final String text = aReport(lastFullSyncKnown: false).text;

      expect(text, contains('Last full sync: still being read'));
      expect(text, isNot(contains('never on this device')));
    });

    test('it says whether writes are queued, and how many', () {
      expect(aReport().text, contains('Waiting to send: nothing'));
      expect(aReport(queued: 1).text, contains('Waiting to send: 1 change'));
      expect(aReport(queued: 4).text, contains('Waiting to send: 4 changes'));
    });

    test('and counts writes that have stopped trying separately', () {
      // The two look identical from the outside and mean entirely different
      // things: one is waiting for a network, the other will sit there for
      // ever unless somebody does something.
      final String text = aReport(queued: 3, stranded: 2).text;

      expect(text, contains('Waiting to send: 3 changes'));
      expect(text, contains('Stopped trying: 2 changes'));
    });

    test('with no line at all when nothing has stopped trying', () {
      // A line reading zero every time is a line people stop reading.
      expect(aReport(queued: 3).text, isNot(contains('Stopped trying')));
    });

    test('it says how the last attempt went', () {
      expect(aReport().text, contains('Last sync attempt: no error reported'));
      expect(
        aReport(lastAttemptFailed: true).text,
        contains('Last sync attempt: failed'),
      );
      expect(
        aReport(isSyncing: true).text,
        contains('Last sync attempt: still running'),
      );
    });

    test('and it tells the sender what they are handing over', () {
      // Addressed to the person about to paste it into a message. Knowing
      // what is in it without reading it line by line is what makes them
      // willing to send it at all.
      expect(aReport().text, contains('Diagnostics only'));
    });
  });

  group('what the report must not say', () {
    /// Every field the report is built from, turned up at once, so a leak
    /// has something to leak.
    ProblemReport loaded() => aReport(
      lastFullSync: DateTime.now().toUtc().subtract(const Duration(days: 2)),
      queued: 7,
      stranded: 2,
      lastAttemptFailed: true,
      commitSha: 'deadbee',
    );

    test('nothing about the person using it', () {
      final String text = loaded().text.toLowerCase();

      // The address, the household code and the identifiers the fake
      // account carries. None of them are inputs to the report at all, and
      // this is the test that notices the day one of them becomes one.
      for (final String secret in <String>[
        FakeAuthGateway.anAccount.email,
        FakeAuthGateway.anAccount.shareCode!,
        FakeAuthGateway.anAccount.userId,
        FakeAuthGateway.anAccount.householdId,
        '@',
      ]) {
        expect(
          text,
          isNot(contains(secret.toLowerCase())),
          reason: '"$secret" reached a report meant to be pasted into a chat',
        );
      }
    });

    test('and nothing about what is in the library', () {
      // A diagnostic that ships somebody's dinner is not a diagnostic
      // anybody should be asked to send.
      final String text = loaded().text.toLowerCase();

      for (final String word in <String>[
        'recipe',
        'meal',
        'ingredient',
        'photo',
        'calorie',
        'breakfast',
      ]) {
        expect(
          text.replaceAll(ProblemReport.assurance.toLowerCase(), ''),
          isNot(contains(word)),
          reason: 'the report mentions $word outside its own assurance line',
        );
      }
    });

    test('and never the text the server sent back', () {
      // The one omission worth arguing about. A sync error is the most
      // useful line there could be and it is free text out of a database,
      // row identifiers and all. What survives is *that* it failed.
      expect(
        loaded().text,
        isNot(contains('PostgrestException')),
        reason: 'no server error text is an input to the report',
      );
      expect(loaded().text, contains('Last sync attempt: failed'));
    });
  });

  group('the screen it is read on', () {
    Future<void> pumpReport(
      WidgetTester tester, {
      Widget page = const ReportProblemScreen(),
      SyncStatus? sync,
      int queued = 0,
      DateTime? lastFullSync,
      double textScale = 1,
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final HearthDatabase db = HearthDatabase.forTesting(
        NativeDatabase.memory(),
      );
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            authGatewayProvider.overrideWithValue(
              FakeAuthGateway(signedIn: FakeAuthGateway.anAccount),
            ),
            // Both are live Drift streams on a device; fake async cannot
            // drive real sqlite, so a real one would never emit and would
            // still be open at teardown — the run hangs rather than fails.
            syncControllerProvider.overrideWith(() => FakeSyncController(sync)),
            pendingWriteCountProvider.overrideWith(
              (Ref ref) => Stream<int>.value(queued),
            ),
            lastFullSyncProvider.overrideWith((Ref ref) async => lastFullSync),
          ],
          child: MaterialApp(theme: HearthTheme.light(), home: page),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    /// What `Clipboard.setData` was handed, or null if it was never called.
    ///
    /// Installed per test: a clipboard assertion that reads a handler
    /// another test left behind proves nothing about this one.
    String? Function() watchClipboard(WidgetTester tester) {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      return () => copied;
    }

    testWidgets('the report is on screen before anything can be copied', (
      WidgetTester tester,
    ) async {
      // CLAUDE.md rule 4: nothing automated hands user data over without a
      // human having seen it first. Here that is the whole of the screen.
      await pumpReport(tester);

      expect(find.text('Report a problem'), findsOneWidget);
      expect(
        find.textContaining('Hearth ${BuildInfo.appVersion}'),
        findsOneWidget,
      );
      expect(find.text('Copy report'), findsOneWidget);
    });

    testWidgets('copying puts exactly the report on the clipboard', (
      WidgetTester tester,
    ) async {
      final DateTime hoursAgo = DateTime.now().toUtc().subtract(
        const Duration(hours: 2),
      );
      await pumpReport(
        tester,
        queued: 3,
        lastFullSync: hoursAgo,
        sync: const SyncStatus.failed('the server said no'),
      );
      final String? Function() copied = watchClipboard(tester);

      await tester.tap(find.text('Copy report'));
      await tester.pumpAndSettle();

      final String? text = copied();
      expect(text, isNotNull, reason: 'nothing reached the clipboard');
      expect(text, contains('Hearth ${BuildInfo.appVersion}'));
      expect(text, contains('data ${BuildInfo.schemaVersion}'));
      expect(text, contains('export ${BuildInfo.exportFormatVersion}'));
      expect(text, contains('Last full sync: 2 hours ago'));
      expect(text, contains('Waiting to send: 3 changes'));
      expect(text, contains('Last sync attempt: failed'));
      // And not the server's own words, which is the whole of why the line
      // above says only that it failed.
      expect(text, isNot(contains('the server said no')));
    });

    testWidgets('and the screen says so afterwards, in words', (
      WidgetTester tester,
    ) async {
      // A clipboard is invisible until somebody pastes. Without this the
      // tap has no observable effect at all, which reads as a dead button.
      await pumpReport(tester);
      watchClipboard(tester);

      expect(find.textContaining('Copied.'), findsNothing);
      await tester.tap(find.text('Copy report'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Copied.'), findsOneWidget);
      // Never a color on its own (spec §6.3): the outcome carries an icon
      // and a sentence.
      expect(
        find.descendant(
          of: find.byType(SettingsMessage),
          matching: find.byIcon(Icons.check_circle_outline),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the control says what it does, and is big enough to hit', (
      WidgetTester tester,
    ) async {
      await pumpReport(tester);
      final SemanticsHandle handle = tester.ensureSemantics();

      final Finder row = find.ancestor(
        of: find.text('Copy report'),
        matching: find.byType(SettingsActionRow),
      );
      expect(
        tester.getSemantics(row),
        matchesSemantics(
          label:
              'Copy report. Puts the diagnostics above on your clipboard, '
              'ready to paste. Nothing is sent anywhere.',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSize(row).height,
        greaterThanOrEqualTo(HearthTouch.minTarget),
      );
      // Not `addTearDown`: the framework checks for a live handle before
      // tear-downs run, so a disposal registered there fails the test it
      // was meant to tidy up after.
      handle.dispose();
    });

    testWidgets('and stays operable with the type turned all the way up', (
      WidgetTester tester,
    ) async {
      // Dynamic type is honored rather than capped (spec §6.3), so what has
      // to give is the layout. The page scrolls; the button has to still be
      // reachable and still work.
      await pumpReport(
        tester,
        textScale: 2,
        size: const Size(320, 568),
        queued: 2,
      );
      final String? Function() copied = watchClipboard(tester);

      // `ensureVisible`, not `scrollUntilVisible`: the page is a short
      // ListView that builds every row, so a finder matches the button
      // while it is still a thousand points below the fold — and a scroll
      // that stops the moment the finder matches never scrolls at all.
      await tester.ensureVisible(find.text('Copy report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy report'));
      await tester.pumpAndSettle();

      expect(copied(), contains('Waiting to send: 2 changes'));
      expect(tester.takeException(), isNull);
    });
  });

  group('getting to it', () {
    testWidgets('Settings has a row that opens the report', (
      WidgetTester tester,
    ) async {
      // A diagnostic nobody can find is a diagnostic nobody sends.
      tester.view.physicalSize = const Size(500, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final HearthDatabase db = HearthDatabase.forTesting(
        NativeDatabase.memory(),
      );
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            authGatewayProvider.overrideWithValue(
              FakeAuthGateway(signedIn: FakeAuthGateway.anAccount),
            ),
            syncControllerProvider.overrideWith(FakeSyncController.new),
            pendingWriteCountProvider.overrideWith(
              (Ref ref) => Stream<int>.value(0),
            ),
            lastFullSyncProvider.overrideWith((Ref ref) async => null),
          ],
          child: MaterialApp(
            theme: HearthTheme.light(),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Report a problem'), findsOneWidget);
      await tester.tap(find.text('Report a problem'));
      await tester.pumpAndSettle();

      expect(find.byType(ReportProblemScreen), findsOneWidget);
      expect(
        find.textContaining('Hearth ${BuildInfo.appVersion}'),
        findsOneWidget,
      );
    });
  });
}
