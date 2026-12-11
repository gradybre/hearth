import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/mappers/plan_mapper.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/planning/meal_plan.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// Review N12. A cook with 320 g of chilli on a plate should not have to
/// divide it by the pot before logging it.
void main() {
  final Food beans = Food(
    id: 'beans',
    name: 'Kidney beans',
    source: FoodSource.manual,
    servingOptions: <ServingOption>[
      ServingOption(
        id: 'beans-100g',
        label: '100 g',
        amount: Quantity.of(100, Units.gram),
        macros: const Macros(kcal: 100, proteinG: 8, carbG: 16, fatG: 1),
      ),
    ],
  );

  Recipe chilli({double servings = 4}) => aRecipe(
    id: 'chilli',
    title: 'Chilli',
    servings: servings,
    ingredients: <RecipeIngredient>[
      RecipeIngredient(
        id: 'ing-beans',
        sectionId: 'sec-chilli',
        sortOrder: 0,
        name: 'Kidney beans',
        quantity: Quantity.of(800, Units.gram),
        foodId: 'beans',
      ),
    ],
  );

  Future<void> openRecipeLog(WidgetTester tester) async {
    await tester.tap(find.text('Diary').last);
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('Add to dinner'));
    await pumpFrames(tester);
    await tester.tap(find.text('Chilli').last);
    await pumpFrames(tester, frames: 12);
  }

  Future<void> weigh(
    WidgetTester tester, {
    required String batch,
    required String eaten,
  }) async {
    final Finder open = find.text('I weighed the batch');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await pumpFrames(tester, frames: 12);
    await tester.enterText(
      find.widgetWithText(TextField, 'Finished batch weight'),
      batch,
    );
    await pumpFrames(tester, frames: 8);
    await tester.enterText(
      find.widgetWithText(TextField, 'How much you ate'),
      eaten,
    );
    await pumpFrames(tester, frames: 12);
  }

  /// Taps the confirm button, scrolling the sheet to it first.
  ///
  /// The confirm view is a `ListView`, which builds lazily: with the weigh
  /// fields open the button has not been built yet, so a finder sees nothing
  /// and `ensureVisible` throws rather than scrolling. `scrollUntilVisible`
  /// does not help either — its own scrollable lookup cannot resolve a
  /// single target inside a modal sheet. Dragging the list builds its way
  /// down, which is what the button needs.
  Future<void> confirmLog(WidgetTester tester) async {
    final Finder log = find.widgetWithText(FilledButton, 'Log it');
    for (int attempt = 0; attempt < 12 && log.evaluate().isEmpty; attempt++) {
      await tester.drag(
        find.byType(ListView).last,
        const Offset(0, -220),
        warnIfMissed: false,
      );
      await pumpFrames(tester);
    }
    expect(
      log,
      findsOneWidget,
      reason: 'The confirm button should be reachable by scrolling.',
    );
    await tester.ensureVisible(log);
    await pumpFrames(tester);
    await tester.tap(log);
    await pumpFrames(tester, frames: 15);
  }

  testWidgets('320 g of a 1,600 g batch logs as a fifth of the pot', (
    WidgetTester tester,
  ) async {
    final db = await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli()],
    );
    await openRecipeLog(tester);
    await weigh(tester, batch: '1600', eaten: '320');

    expect(find.text('20%'), findsOneWidget);
    expect(find.text('Share of the batch'), findsOneWidget);

    await confirmLog(tester);

    final rows = await db.select(db.mealPlanEntries).get();
    final MealPlanEntry entry = PlanMapper.entryToDomain(rows.single);
    expect(entry.servings, closeTo(0.8, 1e-9));
    final MacroSnapshot snapshot = entry.macroSnapshot!;
    expect(snapshot.cookedBatch, isNotNull);
    expect(snapshot.cookedBatch!.batchGrams, 1600);
    expect(snapshot.cookedBatch!.eatenGrams, 320);
    expect(
      snapshot.cookedBatch!.batchServings,
      4,
      reason: 'The yield at log time, frozen with the rest (§4).',
    );
    expect(
      snapshot.macros.kcal,
      closeTo(160, 1e-6),
      reason: '800 g of beans at 100 kcal per 100 g, a fifth of it.',
    );
  });

  testWidgets('a scaled recipe scales the share with it', (
    WidgetTester tester,
  ) async {
    final db = await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli(servings: 6)],
    );
    await openRecipeLog(tester);
    await weigh(tester, batch: '1600', eaten: '320');

    await confirmLog(tester);

    final rows = await db.select(db.mealPlanEntries).get();
    final MealPlanEntry entry = PlanMapper.entryToDomain(rows.single);
    expect(
      entry.servings,
      closeTo(1.2, 1e-9),
      reason: 'A fifth of a six-serving pot is more servings, not more food.',
    );
    expect(
      entry.macroSnapshot!.macros.kcal,
      closeTo(160, 1e-6),
      reason: 'The same plateful either way.',
    );
  });

  testWidgets('half a weight entered says which half is missing', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli()],
    );
    await openRecipeLog(tester);

    final Finder open = find.text('I weighed the batch');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await pumpFrames(tester, frames: 12);
    await tester.enterText(
      find.widgetWithText(TextField, 'Finished batch weight'),
      '1600',
    );
    await pumpFrames(tester, frames: 12);

    expect(
      find.text('Add how much you ate to work out the share.'),
      findsOneWidget,
      reason: '"Enter both weights" leaves you checking the one you filled.',
    );
  });

  testWidgets('it says the weights are the cook\'s, not the ingredients\'', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli()],
    );
    await openRecipeLog(tester);

    final Finder open = find.text('I weighed the batch');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await pumpFrames(tester, frames: 12);

    expect(
      find.textContaining('Nothing is added up from the ingredients'),
      findsOneWidget,
      reason: 'Raw grams are not cooked grams; N12 insists on the cook\'s.',
    );
  });

  testWidgets('going back to servings drops the weights rather than hiding '
      'them', (WidgetTester tester) async {
    final db = await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli()],
    );
    await openRecipeLog(tester);
    await weigh(tester, batch: '1600', eaten: '320');
    expect(find.text('20%'), findsOneWidget);

    final Finder back = find.text('Use servings');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await pumpFrames(tester, frames: 12);
    expect(find.text('20%'), findsNothing);

    await confirmLog(tester);

    final rows = await db.select(db.mealPlanEntries).get();
    final MealPlanEntry entry = PlanMapper.entryToDomain(rows.single);
    expect(
      entry.macroSnapshot!.cookedBatch,
      isNull,
      reason: 'A hidden basis still deciding the portion is undebuggable.',
    );
  });

  testWidgets('a food is not offered a batch weight', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(tester, foods: <Food>[beans]);
    await tester.tap(find.text('Diary').last);
    await pumpFrames(tester);
    await tester.tap(find.byTooltip('Add to dinner'));
    await pumpFrames(tester);
    await tester.tap(find.text('Kidney beans').last);
    await pumpFrames(tester, frames: 12);

    expect(
      find.text('I weighed the batch'),
      findsNothing,
      reason: 'A food already takes a raw weight; a batch is a recipe thing.',
    );
  });
}
