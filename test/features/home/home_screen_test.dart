import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/app/shell/sections.dart';

import '../../support/app_harness.dart';

Future<void> pumpHome(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) => pumpHearthApp(tester, size: size, launchTarget: LaunchTarget.home);

/// What a section's way in answers to on the home screen.
///
/// The room that leads is opened by a link printed "Open Nutrition", and a
/// control's accessible name has to contain the words on it (WCAG 2.5.3) —
/// so the hero's is [AppSection.openLabel] where every row's is
/// [AppSection.semanticLabel].
String wayIn(AppSection section) => section.id == builtSections.first.id
    ? section.openLabel
    // A room with nothing in it is a link in the footer now, not a row:
    // board A1 draws House alone under the hero and names the other two
    // below, and Brendan authorised that in the November handoff. The
    // way in moved; it did not go.
    : section.isFurnished
    ? section.semanticLabel
    : '${section.label}. In development.';

void main() {
  group('the way into the house (spec §6.2)', () {
    testWidgets('the app can open on it', (WidgetTester tester) async {
      await pumpHome(tester);
      await pumpFrames(tester);

      expect(find.text('Hearth'), findsOneWidget);
      // No section chrome: the home screen is above the shell, not inside it.
      expect(find.byKey(const ValueKey<String>('bottom-tabs')), findsNothing);
    });

    testWidgets('every built section is offered as a way in', (
      WidgetTester tester,
    ) async {
      await pumpHome(tester);
      await pumpFrames(tester);

      for (final AppSection section in builtSections) {
        expect(find.text(section.label), findsOneWidget);
        // The sentence belongs to a row, and an empty room has no row:
        // its name in the footer is the whole of what Home says about
        // it, which is what board A1 draws.
        expect(
          find.text(section.blurb),
          section.isFurnished ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('every section on the home screen is somewhere you can go', (
      WidgetTester tester,
    ) async {
      // A dead tile teaches people that tapping does nothing, and they carry
      // that lesson into the tiles that work. Every room has its tabs now, so
      // every card announces itself and every card opens — what is unfinished
      // is said on the screen behind it, not by a card that refuses.
      await pumpHome(tester);
      await pumpFrames(tester);

      final SemanticsHandle handle = tester.ensureSemantics();
      for (final AppSection section in appSections) {
        expect(
          find.bySemanticsLabel(wayIn(section)),
          findsOneWidget,
          reason: '${section.label} is not on the home screen',
        );
      }
      handle.dispose();
    });

    testWidgets('and the empty rooms are still named as empty', (
      WidgetTester tester,
    ) async {
      // Four identical cards, three of them opening on "Not built yet.", is
      // less honest than the wall of promises the footer was written to
      // avoid. Giving the rooms tabs took that footer away with it, because
      // it read `unbuiltSections` — which is now permanently empty — and
      // nothing replaced it. So it asks the rooms whether anything is behind
      // their tabs instead.
      await pumpHome(tester);
      await pumpFrames(tester);

      expect(find.textContaining('In development'), findsOneWidget);
      for (final AppSection section in appSections) {
        // The room that leads is named twice on purpose — once as the hero's
        // heading and once in the link that opens it — so it is counted
        // against where it sits rather than against whether it is finished.
        final bool leads = section.id == builtSections.first.id;
        expect(
          find.textContaining(section.label),
          leads ? findsNWidgets(2) : findsOneWidget,
          reason: leads
              ? '${section.label} leads, so it is its heading and its link'
              : section.isFurnished
              ? '${section.label} is furnished, so it is a row'
              : '${section.label} is empty, so it is only in the footer',
        );
      }
    });

    testWidgets('which is asked of the screens, not of a flag', (
      WidgetTester tester,
    ) async {
      // The same reason `isBuilt` is derived: a boolean saying "furnished"
      // can disagree with a room whose every tab draws the placeholder, and
      // the one that would be believed is the boolean.
      expect(
        appSections
            .where((AppSection s) => s.isFurnished)
            .map((AppSection s) => s.id),
        <String>['nutrition', 'home'],
        reason: 'House is furnished now that the thermostat is a real screen',
      );
    });

    testWidgets('tapping Nutrition goes into the section', (
      WidgetTester tester,
    ) async {
      await pumpHome(tester);
      await pumpFrames(tester);

      // The link, not the heading. The hero is not one big button: the only
      // thing on this screen louder than "open the room" is "log a meal",
      // and nesting one tap target inside another is how a press lands on
      // the wrong one.
      await tester.tap(find.text('Open Nutrition'));
      await pumpFrames(tester);

      // Landed on the section's first tab, with its own tabs under it —
      // which since review N09 is the diary rather than the recipe library.
      expect(find.byKey(const ValueKey<String>('bottom-tabs')), findsOneWidget);
      expect(find.text('Meals'), findsOneWidget);
    });

    testWidgets('settings are reachable from here, since they are the app\'s '
        'and not one room\'s', (WidgetTester tester) async {
      await pumpHome(tester, size: const Size(500, 2400));
      await pumpFrames(tester);

      await tester.tap(find.byTooltip('Settings'));
      await pumpFrames(tester);

      expect(find.text('Appearance'), findsOneWidget);
    });
  });

  group('accessibility of the home screen (spec §6.3)', () {
    testWidgets('each way in says what room it opens', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpHome(tester);
      await pumpFrames(tester);

      for (final AppSection section in builtSections) {
        expect(find.bySemanticsLabel(wayIn(section)), findsOneWidget);
      }
      handle.dispose();
    });

    testWidgets('the cards meet the minimum touch target', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpHome(tester);
      await pumpFrames(tester);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('rendered text meets the contrast guideline', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpHome(tester);
      await pumpFrames(tester);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    for (final Brightness brightness in Brightness.values) {
      final String theme = brightness == Brightness.light ? 'light' : 'dark';
      for (final double scale in <double>[1.0, 2.0, 3.0]) {
        testWidgets('it survives ${scale}x text in $theme', (
          WidgetTester tester,
        ) async {
          // Dynamic type is honoured, not capped: the layout gives way, the
          // text does not stop growing.
          await pumpHearthApp(
            tester,
            launchTarget: LaunchTarget.home,
            textScale: scale,
            brightness: brightness,
          );
          await pumpFrames(tester);

          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('on a wide window (spec §6.2)', () {
    testWidgets('the column stops widening rather than stretching a card '
        'across the desk', (WidgetTester tester) async {
      await pumpHome(tester, size: const Size(1440, 900));
      await pumpFrames(tester);

      final double width = tester.getSize(find.byType(ListView).first).width;
      expect(width, lessThanOrEqualTo(640));
    });
  });
}
