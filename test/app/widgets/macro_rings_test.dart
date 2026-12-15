import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/theme/hearth_typography.dart';
import 'package:hearth/app/widgets/macro_rings.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/day_progress.dart';

/// The ring has to give way to the type, not the other way round (spec §6.3).
///
/// The readout lives inside the arc, and the arc has a diameter: it grows
/// with the text scale until the column it sits in runs out of width, and
/// then it stops. The numbers do not stop. On a 320pt phone at 3× the two
/// lines inside the ring were 68 logical pixels taller than the space inside
/// it, which is clipped content — and clipped content is the one thing §6.3
/// says a scale must never produce.
///
/// It had been within a few pixels of this for a while and tipped over when
/// the app changed typeface, which is the useful part: the failure was a
/// fixed circle holding scalable text, and a face with a larger x-height was
/// only what found it.
void main() {
  DayProgress progress() => DayProgress.from(
    consumed: const Macros(kcal: 1840, proteinG: 148, carbG: 171, fatG: 62),
    targets: const MacroTargets(
      kcal: 2200,
      proteinG: 170,
      carbG: 200,
      fatG: 70,
    ),
  );

  Future<void> pumpRings(
    WidgetTester tester, {
    required Size size,
    required double scale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: MacroRings(progress: progress()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('the rings hold their numbers at every text size', () {
    for (final ({Size size, String where}) device
        in <({Size size, String where})>[
          (size: const Size(390, 844), where: 'a phone'),
          (size: const Size(320, 568), where: 'a small phone'),
        ]) {
      for (final double scale in <double>[1.0, 1.4, 2.0, 3.0]) {
        testWidgets('nothing is clipped at ${scale}x on ${device.where}', (
          WidgetTester tester,
        ) async {
          await pumpRings(tester, size: device.size, scale: scale);
          expect(
            tester.takeException(),
            isNull,
            reason: 'the readout did not fit the ring at ${scale}x',
          );
        });
      }
    }

    for (final ({Size size, String where}) device
        in <({Size size, String where})>[
          (size: const Size(440, 956), where: 'a large phone'),
          (size: const Size(390, 844), where: 'a phone'),
          (size: const Size(320, 568), where: 'a small phone'),
        ]) {
      for (final double scale in <double>[1.0, 1.4, 2.0, 3.0]) {
        testWidgets('a four-digit figure stays on one line at ${scale}x on '
            '${device.where}', (WidgetTester tester) async {
          // The regression. The fit check measured the figure *wrapped* to
          // the space inside the arc, so "1445" broken as "144" over "5"
          // counted as fitting, and the day screen drew it that way.
          await pumpRings(tester, size: device.size, scale: scale);
          final TextStyle style = HearthTextStyles.of(isDark: false)
              .macroReadout;
          final TextPainter oneLine = TextPainter(
            text: TextSpan(text: '1840', style: style),
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.linear(scale),
          )..layout();
          addTearDown(oneLine.dispose);
          expect(
            tester.getRect(find.text('1840')).height,
            moreOrLessEquals(oneLine.height, epsilon: 1),
          );
        });
      }
    }

    testWidgets('the eaten figure is still readable when it steps outside', (
      WidgetTester tester,
    ) async {
      // Giving way means moving the numbers out of the arc, never shrinking
      // them: the figure and its target are both still on screen, at the size
      // the reader asked for.
      await pumpRings(tester, size: const Size(320, 568), scale: 3.0);
      expect(find.text('1840'), findsOneWidget);
      expect(find.text('of 2,200'), findsOneWidget);
      final Text eaten = tester.widget<Text>(find.text('1840'));
      expect(
        eaten.style!.fontSize,
        HearthTextStyles.of(isDark: false).macroReadout.fontSize,
        reason: 'the number is never shrunk to fit a circle',
      );
    });
  });

  testWidgets('with no target, the unit sits beside the figure', (
    WidgetTester tester,
  ) async {
    // The regression. A macro with no target has no ring, and its "g" was a
    // line of its own under the number — read from across the screen, "62"
    // over "g" looked like two unrelated things.
    tester.view.physicalSize = const Size(440, 956);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MacroRings(
              progress: DayProgress.from(
                consumed: const Macros(
                  kcal: 1445,
                  proteinG: 62,
                  carbG: 186,
                  fatG: 45,
                ),
                targets: const MacroTargets(
                  kcal: 2200,
                  proteinG: 0,
                  carbG: 0,
                  fatG: 0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // No unit on a line of its own, and the figure with its unit is one
    // line at the readout's own size.
    expect(find.text('g'), findsNothing);
    final TextPainter oneLine = TextPainter(
      text: TextSpan(
        text: '62',
        style: HearthTextStyles.of(isDark: false).macroReadout,
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    addTearDown(oneLine.dispose);
    expect(
      tester.getRect(find.text('62 g')).height,
      moreOrLessEquals(oneLine.height, epsilon: 1),
    );
    expect(tester.takeException(), isNull);
  });
}
