import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/widgets/form_section.dart';

import '../../support/app_harness.dart';

/// Getting around the food editor after S06 split it in two.
///
/// The editor leads with the task — the name, and the nutrition on the label
/// — and holds the rest in two places: a "Shopping & matching preferences"
/// fold, and a "Serving & package" screen one tap away. A test that wants one
/// of those fields has to say which, and these say it once rather than in
/// thirty places.
///
/// Both take the thing being looked for rather than just doing the tap,
/// because the fold opens itself when it already has something in it. A
/// helper that tapped unconditionally would shut the section it was asked to
/// open — a failure that reads like a missing widget and is in fact an extra
/// tap.
Future<void> revealPreference(WidgetTester tester, Finder target) async {
  final Finder fold = find.widgetWithText(
    FormSection,
    'Shopping & matching preferences',
  );
  if (fold.evaluate().isNotEmpty) {
    // Asked of the section, not of the finder. `AnimatedCrossFade` keeps the
    // folded half in the tree, so `find.text` answers for a field that is
    // collapsed to nothing — and `ensureVisible` on a widget with no height
    // scrolls nowhere, which is how a tap ends up 70 points below the
    // viewport reporting only that a switch did not flip.
    final FormSection section = tester.widget<FormSection>(fold);
    if (section.expanded == false) {
      final Finder header = find.text('Shopping & matching preferences');
      await _bring(tester, header);
      await tester.tap(header);
      await pumpFrames(tester, frames: 8);
    }
  }
  if (target.evaluate().isNotEmpty) await _bring(tester, target.first);
}

/// Scrolls something into view **and settles there**.
///
/// `ensureVisible` only starts the scroll. Tapping without pumping sends the
/// tap to where the widget used to be — which Flutter reports as a hit-test
/// warning and the test reports as a switch that did not flip, two symptoms
/// a long way from the cause.
Future<void> _bring(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await pumpFrames(tester, frames: 4);
}

/// Opens "Serving & package" (S07) from the editor.
///
/// Either way in works — the banner's link or the summary row below the
/// panel — and they land on the same screen; the banner's is the one somebody
/// reading the nutrition figures would reach for.
Future<void> openServingAndPackage(WidgetTester tester) async {
  final Finder link = find.byKey(const Key('edit-serving-and-package'));
  await _bring(tester, link);
  await tester.tap(link);
  await pumpFrames(tester, frames: 12);
}

/// Comes back from S07, keeping what was entered there.
///
/// S07 edits a copy: nothing it does reaches the food until this, and even
/// then only until the editor's own Save.
Future<void> useThesePortions(WidgetTester tester) async {
  final Finder done = find.widgetWithText(FilledButton, 'Use these portions');
  await _bring(tester, done);
  await tester.tap(done);
  await pumpFrames(tester, frames: 12);
}
