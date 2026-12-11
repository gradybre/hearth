import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../../support/swept_surfaces.dart';

/// Non-negotiable 6 against N12's new fields: dynamic type honoured, labels
/// on everything interactive, and never colour alone.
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
        macros: const Macros(kcal: 100, proteinG: 8),
      ),
    ],
  );
  final Recipe chilli = aRecipe(
    id: 'chilli',
    title: 'Chilli',
    servings: 4,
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

  Future<void> openWeighing(WidgetTester tester) async {
    await SweepTools(tester).reach(find.byTooltip('Add to dinner'));
    final Finder recipe = find.text('Chilli');
    for (int i = 0; i < 12 && recipe.evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(ListView).last,
        const Offset(0, -220),
        warnIfMissed: false,
      );
      await pumpFrames(tester);
    }
    await tester.ensureVisible(recipe.last);
    await pumpFrames(tester);
    await tester.tap(recipe.last);
    await pumpFrames(tester, frames: 12);
    final Finder open = find.text('I weighed the batch');
    for (int i = 0; i < 12 && open.evaluate().isEmpty; i++) {
      await tester.drag(
        find.byType(ListView).last,
        const Offset(0, -220),
        warnIfMissed: false,
      );
      await pumpFrames(tester);
    }
    await tester.tap(open);
    await pumpFrames(tester, frames: 12);
  }

  for (final double scale in <double>[1, 2, 3]) {
    testWidgets('the weigh fields survive ${scale}x on a small phone', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        foods: <Food>[beans],
        recipes: <Recipe>[chilli],
        size: const Size(320, 568),
        textScale: scale,
        launchTarget: LaunchTarget.today,
      );
      await openWeighing(tester);

      expect(find.text('Finished batch weight'), findsWidgets);
      expect(find.text('How much you ate'), findsWidgets);
      expect(
        tester.takeException(),
        isNull,
        reason:
            'No overflow at ${scale}x — the labels are the part that '
            'would be cut, which is why the fields are stacked.',
      );
    });
  }

  testWidgets('the way back out is named, not just an icon', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli],
      launchTarget: LaunchTarget.today,
    );
    await openWeighing(tester);

    final Finder back = find.text('Use servings');
    expect(back, findsOneWidget);
    expect(
      tester.widget<Text>(back).semanticsLabel,
      'Use servings instead of weight',
      reason: 'Two words on screen, the whole choice to a screen reader.',
    );
  });

  testWidgets('the share is labelled, not implied by position or colour', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      foods: <Food>[beans],
      recipes: <Recipe>[chilli],
      launchTarget: LaunchTarget.today,
    );
    await openWeighing(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Finished batch weight'),
      '1600',
    );
    await pumpFrames(tester, frames: 8);
    await tester.enterText(
      find.widgetWithText(TextField, 'How much you ate'),
      '320',
    );
    await pumpFrames(tester, frames: 12);

    // Both numbers carry their own words (N10's labelled context), so
    // neither "20%" nor "0.8" has to be read off its position.
    expect(find.text('Share of the batch'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    expect(find.text('Counts as'), findsOneWidget);
    // Twice, deliberately: the fact pair says what the weights come to, and
    // the portion field now holds it, because a weighed batch *sets* the
    // count rather than describing it.
    expect(find.text('0.8'), findsNWidgets(2));
  });
}
