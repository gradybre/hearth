import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// How tall a meal row is allowed to get (spec §5.6, §6.3).
///
/// A slot holds more than one thing, and the day screen's promise is that
/// you can see what you ate without scrolling past a summary of it. A
/// packaged food carries its whole shelf name — "Kirkland Signature Organic
/// Roasted Chicken Breast Strips" — and at 390 points that ran to three
/// lines of serif, making its row 173 points against a short name's 121.
/// Four of them in one slot was 588 points: more than a screen, for one meal.
///
/// The numbers below are the measured "before", so a regression has to walk
/// back past a figure somebody wrote down rather than past a feeling.
const double _wasShort = 121;
const double _wasLong = 173;

const Macros _macros = Macros(kcal: 240, proteinG: 12);

const String _short = 'Oats';
const String _long = 'Kirkland Signature Organic Roasted Chicken Breast Strips';

Future<void> _pumpDay(
  WidgetTester tester, {
  double scale = 1,
  Size size = const Size(390, 844),
  bool logged = true,
}) async {
  await pumpHearthApp(
    tester,
    size: size,
    textScale: scale,
    foods: <Food>[
      for (final (int i, String name) in <String>[_short, _long].indexed)
        aFood(
          name,
          id: 'f$i',
          servingOptions: <ServingOption>[
            aServing(amount: 100, unit: Units.gram, macros: _macros),
          ],
        ),
    ],
    entries: <MealPlanEntry>[
      for (final (int i, String name) in <String>[_short, _long].indexed)
        if (logged)
          MealPlanEntry(
            id: 'e$i',
            dayId: 'day-1',
            slot: MealSlot.breakfast,
            refType: PlanRefType.food,
            refId: 'f$i',
            servings: 1,
          ).log(
            liveMacros: _macros,
            at: DateTime.utc(2026, 9, 7, 8),
            label: name,
            coverage: NutrientCoverage.ofOne(_macros),
          )
        else
          MealPlanEntry(
            id: 'e$i',
            dayId: 'day-1',
            slot: MealSlot.breakfast,
            refType: PlanRefType.food,
            refId: 'f$i',
            servings: 1,
          ),
    ],
  );
  await tester.tap(tabFor('/plan'));
  await pumpFrames(tester, frames: 12);
}

double _rowHeight(WidgetTester tester, int index) =>
    tester.getRect(find.byKey(ValueKey<String>('meal-open-e$index'))).height;

int _lineCount(WidgetTester tester, String name) => tester
    .renderObject<RenderParagraph>(
      find.descendant(of: find.text(name), matching: find.byType(RichText)),
    )
    .getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: name.length),
    )
    .map((TextBox box) => box.top)
    .toSet()
    .length;

void main() {
  testWidgets('a long dish name stops at two lines', (
    WidgetTester tester,
  ) async {
    await _pumpDay(tester);

    expect(_lineCount(tester, _short), 1);
    expect(
      _lineCount(tester, _long),
      lessThanOrEqualTo(2),
      reason: 'the long name is back to filling the row',
    );
  });

  testWidgets('and both rows are shorter than they were', (
    WidgetTester tester,
  ) async {
    await _pumpDay(tester);

    final double short = _rowHeight(tester, 0);
    final double long = _rowHeight(tester, 1);

    // Every row gains, not only the long one: the state and the calories
    // used to take a line each and now share one.
    expect(
      short,
      lessThan(_wasShort),
      reason: 'the short row was $_wasShort and is $short',
    );
    expect(
      long,
      lessThan(_wasLong),
      reason: 'the long row was $_wasLong and is $long',
    );
    // And the gap between a long row and a short one has closed, which is
    // the part that made a slot of packaged foods unreadable.
    expect(
      long - short,
      lessThan(_wasLong - _wasShort),
      reason: 'long $long vs short $short',
    );
  });

  testWidgets('the state and the calories share a line', (
    WidgetTester tester,
  ) async {
    await _pumpDay(tester);

    final Rect state = tester.getRect(find.text('Logged').first);
    final Rect calories = tester.getRect(find.text('240 kcal').first);

    expect(
      state.top < calories.bottom && calories.top < state.bottom,
      isTrue,
      reason: 'they are on separate lines again: $state vs $calories',
    );
    expect(calories.left, greaterThan(state.right));
  });

  testWidgets('a planned row says so on that same line', (
    WidgetTester tester,
  ) async {
    await _pumpDay(tester, logged: false);

    final Rect state = tester.getRect(find.text('Planned').first);
    final Rect calories = tester.getRect(find.text('240 kcal').first);

    expect(state.top < calories.bottom && calories.top < state.bottom, isTrue);
  });

  testWidgets('and enlarged text gets more of the name, not the same two '
      'lines', (WidgetTester tester) async {
    // §6.3 asks for dynamic type honoured rather than capped. A fixed two
    // lines around a growing label is the same fault one step along: the
    // cap has to grow with the setting.
    await _pumpDay(tester, scale: 3, size: const Size(320, 568));
    // At three times the text on a 320pt phone the meals are a long way
    // below the summary, so the row has to be brought into the viewport
    // before there is anything to measure.
    await tester.scrollUntilVisible(
      find.text(_long),
      240,
      scrollable: find
          .byWidgetPredicate(
            (Widget widget) =>
                widget is Scrollable &&
                (widget.axisDirection == AxisDirection.down ||
                    widget.axisDirection == AxisDirection.up),
          )
          .last,
      maxScrolls: 60,
    );
    await pumpFrames(tester, frames: 8);

    expect(tester.takeException(), isNull);
    expect(
      _lineCount(tester, _long),
      greaterThan(2),
      reason: 'the name was capped at the ordinary two lines at 3x text',
    );
  });
}
