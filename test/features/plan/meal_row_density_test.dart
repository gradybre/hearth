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
  bool secondPlanned = false,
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
        if (logged && !(secondPlanned && i == 1))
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
  testWidgets('meal columns sum its entries while the day counts logged food', (
    tester,
  ) async {
    await _pumpDay(tester, secondPlanned: true);
    final meal = find.byKey(const ValueKey('meal-totals-breakfast'));
    expect(
      find.descendant(of: meal, matching: find.text('480')),
      findsOneWidget,
    );
    final protein = find.descendant(of: meal, matching: find.text('24 g'));
    expect(protein, findsOneWidget);
    final header = find.text('Protein').last;
    expect(
      tester.getBottomRight(protein).dx,
      closeTo(tester.getBottomRight(header).dx, .01),
    );
    expect(find.text('Logged + planned'), findsOneWidget);
    final daily = tester.widget<Semantics>(
      find.byKey(const ValueKey('macro-total-protein')),
    );
    expect(daily.properties.label, contains('12'));
  });

  testWidgets('large type keeps nutrient names beside wrapped meal values', (
    tester,
  ) async {
    await _pumpDay(tester, size: const Size(320, 780), scale: 2);
    final meal = find.byKey(const ValueKey('meal-totals-breakfast'));
    await tester.scrollUntilVisible(
      meal,
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.descendant(of: meal, matching: find.text('Protein 24 g')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: meal, matching: find.byTooltip('Add to breakfast')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'planned recipe shows unknown or partial totals when ingredients are missing',
    (tester) async {
      await pumpHearthApp(
        tester,
        foods: [aFoodPer100g('Milk', id: 'milk', kcal: 240, protein: 12)],
        recipes: [
          for (final partial in [false, true])
            aRecipe(
              id: 'recipe-$partial',
              servings: 1,
              ingredients: [
                anIngredient('Unmatched beans', amount: 100, unit: Units.gram),
                if (partial)
                  anIngredient(
                    'Milk',
                    foodId: 'milk',
                    amount: 100,
                    unit: Units.gram,
                  ),
              ],
            ),
        ],
        entries: [
          for (final partial in [false, true])
            MealPlanEntry(
              id: 'entry-$partial',
              dayId: 'day-1',
              slot: partial ? MealSlot.lunch : MealSlot.breakfast,
              refType: PlanRefType.recipe,
              refId: 'recipe-$partial',
              servings: 1,
            ),
        ],
      );
      await tester.tap(tabFor('/plan'));
      await pumpFrames(tester, frames: 12);
      final breakfast = find.byKey(const ValueKey('meal-totals-breakfast'));
      expect(
        find.descendant(of: breakfast, matching: find.text('—')),
        findsNWidgets(4),
      );
      expect(find.text('Nutrition unavailable'), findsOneWidget);
      final lunch = find.byKey(const ValueKey('meal-totals-lunch'));
      await tester.scrollUntilVisible(
        lunch,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(
        find.descendant(of: lunch, matching: find.text('12 g')),
        findsOneWidget,
      );
      expect(find.text('Known meal subtotal · incomplete'), findsOneWidget);
      expect(find.text('240 kcal known'), findsOneWidget);
      expect(
        find.descendant(of: lunch, matching: find.text('Protein')),
        findsOneWidget,
      );
    },
  );

  // A meal total is null only when *nothing* in it is known, and the column
  // renders that as a dash. Zero is a different answer: a packet of seasoning
  // really does carry no macros, and a day that hides it behind a dash looks
  // like a day that failed to read the food. The two collapse the moment
  // somebody writes `total.isZero ? null : total` — which every other test in
  // this file would still pass — so the distinction gets one of its own.
  testWidgets('a meal whose food is genuinely zero shows zero, not a dash', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[
        aFood(
          'Steakburger seasoning',
          id: 'seasoning',
          servingOptions: <ServingOption>[
            aServing(amount: 1, unit: Units.item, macros: Macros.zero),
          ],
        ),
      ],
      entries: <MealPlanEntry>[
        const MealPlanEntry(
          id: 'entry-zero',
          dayId: 'day-1',
          slot: MealSlot.breakfast,
          refType: PlanRefType.food,
          refId: 'seasoning',
          servings: 1,
        ).log(
          liveMacros: Macros.zero,
          at: DateTime.utc(2026, 9, 7, 8),
          label: 'Steakburger seasoning',
          coverage: NutrientCoverage.ofOne(Macros.zero),
        ),
      ],
    );
    await tester.tap(tabFor('/plan'));
    await pumpFrames(tester, frames: 12);

    final Finder meal = find.byKey(const ValueKey('meal-totals-breakfast'));
    expect(find.descendant(of: meal, matching: find.text('0')), findsOneWidget);
    expect(
      find.descendant(of: meal, matching: find.text('0 g')),
      findsNWidgets(3),
    );
    expect(find.descendant(of: meal, matching: find.text('—')), findsNothing);
    // And no qualifier line: nothing here is unknown or outstanding.
    expect(find.text('Meal totals unavailable'), findsNothing);
    expect(find.text('Known meal subtotal · incomplete'), findsNothing);
  });

  // The same distinction one level up, where it is easier to get wrong.
  // "No ingredient resolved" is not the same as "nothing is known": a recipe
  // of water and ice has every line deliberately marked no-match-needed, so
  // nothing resolved and nothing is a gap either. `isIncomplete` is false —
  // the app is not missing anything — and the honest total is zero. Reading
  // only `any(isResolved)` reports that as unavailable, which is the app
  // claiming ignorance about a recipe it fully understands.
  testWidgets('a recipe with nothing to count is zero, not unavailable', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      recipes: [
        aRecipe(
          id: 'water',
          servings: 1,
          ingredients: [
            anIngredient('Water', needsNoMatch: true),
            anIngredient('Ice', needsNoMatch: true),
          ],
        ),
      ],
      entries: <MealPlanEntry>[
        const MealPlanEntry(
          id: 'entry-water',
          dayId: 'day-1',
          slot: MealSlot.breakfast,
          refType: PlanRefType.recipe,
          refId: 'water',
          servings: 1,
        ),
      ],
    );
    await tester.tap(tabFor('/plan'));
    await pumpFrames(tester, frames: 12);

    final Finder meal = find.byKey(const ValueKey('meal-totals-breakfast'));
    expect(find.descendant(of: meal, matching: find.text('—')), findsNothing);
    expect(find.descendant(of: meal, matching: find.text('0')), findsOneWidget);
    expect(find.text('Meal totals unavailable'), findsNothing);
    expect(find.text('Nutrition unavailable'), findsNothing);
  });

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
