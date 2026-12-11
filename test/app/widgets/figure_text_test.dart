import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/theme/hearth_typography.dart';
import 'package:hearth/app/widgets/figure_text.dart';

/// Tabular figures belong to the figures (spec §6.1).
///
/// The serif's `tnum` widens the space glyph as well as the digits, so a
/// headline set entirely in tabular figures reads "2,100  kcal  left" with a
/// hole after every word. The sans's does not, which is why this was
/// invisible for as long as the serif was the only one and nobody set a
/// sentence in it.
void main() {
  double widthOf(InlineSpan span) {
    final TextPainter painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  final TextStyle hero = HearthTypography.heroReadout(isDark: false);

  testWidgets('words keep their own spacing beside a figure', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(body: FigureText('2,100 kcal left', style: hero)),
      ),
    );

    final RichText rendered = tester.widget<RichText>(find.byType(RichText));
    final double mixed = widthOf(rendered.text);
    final double allTabular = widthOf(
      TextSpan(
        text: '2,100 kcal left',
        style: hero.copyWith(
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
    expect(
      mixed,
      lessThan(allTabular),
      reason: 'the spaces are no longer padded to a digit width',
    );
  });

  testWidgets('the digits still hold their column', (
    WidgetTester tester,
  ) async {
    // The reason the feature is there at all: a readout counting down must
    // not shift sideways as its digits change.
    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(body: FigureText('1,111 kcal left', style: hero)),
      ),
    );
    final double ones = widthOf(
      tester.widget<RichText>(find.byType(RichText)).text,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(body: FigureText('2,890 kcal left', style: hero)),
      ),
    );
    final double others = widthOf(
      tester.widget<RichText>(find.byType(RichText)).text,
    );

    expect(ones, closeTo(others, 0.01));
  });

  testWidgets('a full stop ending a sentence is not part of a number', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(body: FigureText('Logged 3 meals.', style: hero)),
      ),
    );
    final InlineSpan span = tester.widget<RichText>(find.byType(RichText)).text;
    final List<String> tabularRuns = <String>[];
    span.visitChildren((InlineSpan child) {
      if (child is TextSpan && child.style?.fontFeatures != null) {
        tabularRuns.add(child.text!);
      }
      return true;
    });
    expect(tabularRuns, <String>['3']);
  });
}
