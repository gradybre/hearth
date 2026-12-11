import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/domain/planning/meal_plan.dart';

import '../../support/app_harness.dart';
import '../../support/swept_surfaces.dart';

/// The week's heading is never a truncated word (review N10).
///
/// The review reported "Week pl…". The header already measures whether a
/// title fits before choosing a role for it, and drops the heading
/// altogether when none does — so this is the test that says whether that
/// measurement actually holds, across the sizes and text scales where a
/// 9-character word is tight.
///
/// `maxLines: 1` with `softWrap: false` means a failure here is silent: no
/// overflow is painted and no exception is thrown. An ellipsis is the only
/// evidence, which is why it needs asserting rather than looking at.
void main() {
  Future<void> openWeek(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    await pumpHearthApp(
      tester,
      size: size,
      textScale: textScale,
      launchTarget: LaunchTarget.today,
      entries: const <MealPlanEntry>[],
    );
    await pumpFrames(tester, frames: 8);
    await SweepTools(tester).planView('Week');
    await pumpFrames(tester, frames: 8);
  }

  /// Every string the screen is actually cutting off.
  ///
  /// `overflow: TextOverflow.ellipsis` is a declaration, not a symptom —
  /// the tab labels all carry it and none of them is clipped. The render
  /// object is what knows: `didExceedMaxLines` is true only when the text
  /// did not fit the line it was given. My first version of this test
  /// asserted on the widget's property and "failed" on seven labels that
  /// were perfectly intact.
  List<String> clipped(WidgetTester tester) => <String>[
    for (final Element element in find.byType(Text).evaluate())
      if (element.renderObject case final RenderParagraph p
          when p.didExceedMaxLines)
        if ((element.widget as Text).data case final String data) data,
  ];

  for (final (String name, Size size) in <(String, Size)>[
    ('a small phone', const Size(320, 568)),
    ('an ordinary phone', const Size(390, 844)),
  ]) {
    for (final double scale in <double>[1, 1.5, 2, 3]) {
      testWidgets('$name at ${scale}x shows a whole heading or none', (
        WidgetTester tester,
      ) async {
        await openWeek(tester, size: size, textScale: scale);

        // Either the whole words, or nothing — the header's own rule.
        final Finder heading = find.text('Week plan');
        if (heading.evaluate().isNotEmpty) {
          final Text widget = tester.widget<Text>(heading);
          expect(
            tester.getSize(heading).width,
            lessThanOrEqualTo(size.width),
            reason: 'a heading wider than the phone is a truncated heading',
          );
          expect(widget.data, 'Week plan', reason: 'the whole name');
        }

        expect(
          clipped(tester),
          isNot(contains('Week plan')),
          reason: 'this is the "Week pl…" the review saw',
        );
      });
    }
  }
}
