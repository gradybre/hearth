import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/planning/nutrient_coverage.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// One boundary between every pair of meals, whether or not either has
/// anything in it (review N23).
///
/// The day used to draw no section divider at all. What read as one was each
/// *entry row's* own bottom border, so a meal with food in it ended in a rule
/// and an empty meal ended in nothing — empty Breakfast ran straight into
/// Lunch with no line between them, which is the screenshot this came from.
///
/// The rule is therefore: exactly one horizontal line between adjacent
/// sections, never two, counted by looking at what is painted rather than at
/// which widget drew it. A fix that gave empty meals a divider and left the
/// last row's border in place would double every occupied boundary, and a
/// test that counted dividers by name would not notice.
void main() {
  const Macros oats = Macros(kcal: 400, proteinG: 20, carbG: 60, fatG: 9);

  Food food() => aFood(
    'Oats with berries',
    id: 'oats',
    servingOptions: <ServingOption>[
      aServing(id: 'oats-serving', amount: 100, unit: Units.gram, macros: oats),
    ],
  );

  MealPlanEntry planned(MealSlot slot, String id) => MealPlanEntry(
    id: id,
    dayId: 'day',
    slot: slot,
    refType: PlanRefType.food,
    refId: 'oats',
    servingOptionId: 'oats-serving',
    servings: 1,
  );

  MealPlanEntry logged(MealSlot slot, String id, DateTime date) =>
      planned(slot, id).log(
        liveMacros: oats,
        at: date.add(const Duration(hours: 8)),
        label: 'Oats with berries',
        coverage: const NutrientCoverage.allComplete(),
      );

  /// Every horizontal hairline the day paints, as a rect in global
  /// coordinates, read from the render tree rather than from a widget's name.
  ///
  /// `DecoratedBox` and `ColoredBox` only: a `Container` *builds* one of
  /// those, so counting the Container as well as what it builds reports every
  /// rule twice — which is how the first draft of this test read a single
  /// border as a doubled boundary.
  List<Rect> rules(WidgetTester tester) {
    final List<Rect> found = <Rect>[];
    void visit(Element element) {
      final Widget widget = element.widget;
      final RenderObject? object = element.renderObject;
      if (object is RenderBox && object.hasSize) {
        final Offset at = object.localToGlobal(Offset.zero);
        if (widget is DecoratedBox && widget.decoration is BoxDecoration) {
          final BoxDecoration decoration = widget.decoration as BoxDecoration;
          final Border? border = decoration.border is Border
              ? decoration.border! as Border
              : null;
          if (border != null && border.bottom.width > 0) {
            found.add(
              Rect.fromLTWH(
                at.dx,
                at.dy + object.size.height - border.bottom.width,
                object.size.width,
                border.bottom.width,
              ),
            );
          }
        }
        // A rule drawn as a thin band of colour rather than as an edge. Wide
        // enough to be a boundary and not, say, the sliver of a progress bar.
        if (widget is ColoredBox &&
            object.size.height <= 2 &&
            object.size.width > 100) {
          found.add(
            Rect.fromLTWH(at.dx, at.dy, object.size.width, object.size.height),
          );
        }
      }
      element.visitChildren(visit);
    }

    visit(tester.element(find.byType(MaterialApp)));
    return found;
  }

  /// How many hairlines sit strictly between two meals' headings.
  int boundariesBetween(WidgetTester tester, MealSlot above, MealSlot below) {
    final double top = tester.getRect(find.text(above.label).first).bottom;
    final double bottom = tester.getRect(find.text(below.label).first).top;
    return rules(tester)
        .where((Rect r) => r.top > top && r.bottom <= bottom + 0.5)
        .length;
  }

  Future<void> openDay(
    WidgetTester tester, {
    required List<MealPlanEntry> entries,
    Brightness brightness = Brightness.light,
  }) async {
    await pumpHearthApp(
      tester,
      size: const Size(390, 1600),
      brightness: brightness,
      foods: <Food>[food()],
      entries: entries,
    );
    await SweepTools(tester).tab('Diary');
    await pumpFrames(tester, frames: 8);
  }

  final DateTime today = DateTime.now();

  testWidgets('an empty meal between two full ones keeps both boundaries', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[
        logged(MealSlot.preworkout, 'a', today),
        logged(MealSlot.lunch, 'b', today),
      ],
    );
    expect(
      boundariesBetween(tester, MealSlot.preworkout, MealSlot.breakfast),
      1,
      reason: 'a full meal above an empty one',
    );
    expect(
      boundariesBetween(tester, MealSlot.breakfast, MealSlot.lunch),
      1,
      reason: 'empty Breakfast must not run into Lunch',
    );
  });

  testWidgets('two empty meals in a row are still two meals', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[logged(MealSlot.preworkout, 'a', today)],
    );
    for (final (MealSlot, MealSlot) pair in <(MealSlot, MealSlot)>[
      (MealSlot.breakfast, MealSlot.lunch),
      (MealSlot.lunch, MealSlot.dinner),
      (MealSlot.dinner, MealSlot.snack),
    ]) {
      expect(
        boundariesBetween(tester, pair.$1, pair.$2),
        1,
        reason: '${pair.$1.label} above ${pair.$2.label}',
      );
    }
  });

  testWidgets('an entirely empty day has four boundaries, not none', (
    WidgetTester tester,
  ) async {
    await openDay(tester, entries: <MealPlanEntry>[]);
    for (int i = 0; i < MealSlot.values.length - 1; i++) {
      expect(
        boundariesBetween(tester, MealSlot.values[i], MealSlot.values[i + 1]),
        1,
        reason:
            'between ${MealSlot.values[i].label} and '
            '${MealSlot.values[i + 1].label}',
      );
    }
  });

  testWidgets('a planned-only meal counts as occupied, and does not double', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[
        planned(MealSlot.breakfast, 'a'),
        logged(MealSlot.lunch, 'b', today),
      ],
    );
    expect(boundariesBetween(tester, MealSlot.breakfast, MealSlot.lunch), 1);
    expect(boundariesBetween(tester, MealSlot.lunch, MealSlot.dinner), 1);
  });

  testWidgets('several entries in one meal still end in a single boundary', (
    WidgetTester tester,
  ) async {
    await openDay(
      tester,
      entries: <MealPlanEntry>[
        logged(MealSlot.lunch, 'a', today),
        logged(MealSlot.lunch, 'b', today),
        logged(MealSlot.lunch, 'c', today),
      ],
    );
    // Three rows means two rules *inside* the meal, which is the row
    // treatment and not a boundary. What must be single is what follows the
    // last row, so this measures from there rather than from the heading.
    final double afterLastRow = tester
        .getRect(find.text('Oats with berries').last)
        .bottom;
    final double nextHeading = tester
        .getRect(find.text(MealSlot.dinner.label).first)
        .top;
    expect(
      rules(tester)
          .where(
            (Rect r) => r.top > afterLastRow && r.bottom <= nextHeading + 0.5,
          )
          .length,
      1,
      reason: 'the meal ends in one line, not in a row border and a rule',
    );
  });

  testWidgets('the boundaries survive dark mode', (WidgetTester tester) async {
    await openDay(
      tester,
      brightness: Brightness.dark,
      entries: <MealPlanEntry>[logged(MealSlot.lunch, 'a', today)],
    );
    expect(boundariesBetween(tester, MealSlot.breakfast, MealSlot.lunch), 1);
    expect(boundariesBetween(tester, MealSlot.lunch, MealSlot.dinner), 1);
  });
}
