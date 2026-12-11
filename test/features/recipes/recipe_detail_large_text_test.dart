import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/recipes/recipe_detail_screen.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

Future<void> _reach(WidgetTester tester, String text) async {
  final Finder matches = find.text(text);
  if (matches.evaluate().isEmpty) {
    // The innermost vertical scrollable: when a sheet is up it is the
    // sheet's own list, and scrolling the page behind it would move
    // nothing. (`.first` is the page, and choosing it here broke
    // reaching Cancel inside the shopping sheet.)
    final Finder page = find
        .byWidgetPredicate(
          (Widget w) =>
              w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .last;
    final ScrollableState scrollable = tester.state(page);
    scrollable.position.jumpTo(0);
    await pumpFrames(tester);
    // 400 a step, not 160. Nutrition is the last thing in the reader
    // now rather than the second, and at three times the text on a 320pt
    // phone the page above it is several thousand points long — fifty
    // steps of 160 stopped short of the bottom and reported the control
    // missing.
    await tester.scrollUntilVisible(
      matches,
      400,
      scrollable: page,
      maxScrolls: 200,
    );
  }
  final Finder finder = matches.last;
  await tester.ensureVisible(finder);
  await pumpFrames(tester);
  expect(finder.hitTestable(), findsOneWidget);
}

Future<void> _press(WidgetTester tester, String text) async {
  await _reach(tester, text);
  await tester.tap(find.text(text).last);
  await pumpFrames(tester, frames: 12);
}

void main() {
  for (final double textScale in <double>[1, 3]) {
    testWidgets(
      'detail actions and both nutrition bases work at 320 by 568, $textScale text',
      (WidgetTester tester) async {
        final Recipe recipe = aRecipe(
          id: 'supper',
          title: 'Bean supper',
          servings: 4,
          ingredients: <RecipeIngredient>[
            anIngredient(
              'white beans',
              amount: 2,
              unit: Units.can,
              foodId: 'beans',
            ),
          ],
          steps: <RecipeStep>[aStep('Warm the white beans.')],
        );
        await pumpHearthApp(
          tester,
          startTab: 'Recipes',
          size: const Size(320, 568),
          textScale: textScale,
          viewPadding: const EdgeInsets.fromLTRB(0, 24, 0, 34),
          recipes: <Recipe>[recipe],
          foods: <Food>[
            aFood(
              'White beans',
              id: 'beans',
              servingOptions: <ServingOption>[
                aServing(
                  amount: 1,
                  unit: Units.can,
                  macros: const Macros(
                    kcal: 400,
                    proteinG: 30,
                    carbG: 60,
                    fatG: 3,
                    fiberG: 12,
                    sodiumMg: 240,
                  ),
                ),
              ],
            ),
          ],
        );
        await pumpFrames(tester);
        await _press(tester, 'Bean supper');
        await _reach(tester, 'Start cooking');
        await _reach(tester, 'Plan');
        await _press(tester, 'Shop');
        await _press(tester, 'Cancel');
        // Scale first, then read. The walk used to open nutrition, read
        // both bases, scale, and read them again — which worked while
        // the figures sat near the top of the reader. They are the last
        // thing in it now, behind the disclosure board B ends on, and
        // the stepper that scales them is a screen above: every scale
        // sent the page back up to the Ingredients heading and left the
        // figures unbuilt below. Scaling once and reading afterwards
        // exercises the same two bases against the same scaled recipe.
        await _press(tester, '2×');
        await _press(tester, 'Nutrition per serving');
        await _press(tester, 'Whole dish');
        await _reach(
          tester,
          '8 servings · 200 kcal each · 1600 kcal whole dish',
        );
        // And back, with the chip itself as the evidence rather than a
        // figure: "200" is the per-serving calorie count and also a
        // substring of the whole-dish line above it, so finding it says
        // less than finding the control that chose it.
        await _press(tester, 'Per serving');
        expect(
          tester
              .widgetList<ChoiceChip>(find.byType(ChoiceChip))
              .where((ChoiceChip c) => c.selected)
              .length,
          1,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final double badYield in <double>[double.nan, double.infinity]) {
    testWidgets(
      'malformed yield $badYield remains readable and cannot falsely Shop',
      (WidgetTester tester) async {
        // A provider override models malformed incoming data without asking
        // SQLite to store a non-finite number in a required numeric column.
        final Recipe stored = aRecipe(
          id: 'malformed',
          title: 'Unreadable yield',
        );
        final Recipe malformed = aRecipe(
          id: stored.id,
          title: stored.title,
          servings: badYield,
          ingredients: <RecipeIngredient>[
            anIngredient('beans', amount: 1, unit: Units.can),
          ],
        );
        await pumpHearthApp(
          tester,
          startTab: 'Recipes',
          recipes: <Recipe>[stored],
          extraOverrides: [
            recipeByIdProvider(stored.id)
                .overrideWith((Ref ref) async => malformed),
          ],
        );
        await pumpFrames(tester);
        await _press(tester, stored.title);
        expect(find.text('Yield not set'), findsOneWidget);
        await openNutritionDetails(tester);
        expect(
          find.text('Set a recipe yield to see nutrition per serving.'),
          findsOneWidget,
        );
        await _press(tester, 'Shop');
        expect(find.textContaining('positive recipe yield'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Add to the list'),
              )
              .onPressed,
          isNull,
        );
        await _press(tester, 'Cancel');
        expect(find.byType(RecipeDetailScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
