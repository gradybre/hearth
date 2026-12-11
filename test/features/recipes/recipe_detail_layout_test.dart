import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/recipes/scale_control.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

Recipe stew({double servings = 10}) => aRecipe(
  id: 'r-stew',
  title: 'Chicken pot pie stew',
  servings: servings,
  ingredients: <RecipeIngredient>[
    anIngredient('chicken breast', amount: 3, unit: Units.pound),
    anIngredient('frozen peas', amount: 24, unit: Units.ounce),
  ],
  steps: <RecipeStep>[aStep('Put it all in the slow cooker.')],
);

Future<void> openStew(
  WidgetTester tester, {
  Recipe? recipe,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  final Recipe chosen = recipe ?? stew();
  await pumpHearthApp(
    tester,
    startTab: 'Recipes',
    size: size,
    textScale: textScale,
    recipes: <Recipe>[chosen],
  );
  await pumpFrames(tester);
  // The row, not the reader. On a wide window the pane has already
  // opened this recipe, so its name is on screen twice — and a restaurant
  // order is in the library's other half (S22).
  if (chosen.kind == RecipeKind.eatenOut) {
    await tester.tap(find.byKey(const Key('recipe-scope-Restaurant orders')));
    await pumpFrames(tester, frames: 12);
  }
  // Scrolled to at large text: the heading, the household line and the
  // scope switch are most of a 320pt phone's height at three times the
  // text, so the first row is below them and has not been built.
  if (find.text(chosen.title).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(chosen.title),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.tap(find.text(chosen.title).first);
  await pumpFrames(tester, frames: 12);
}

/// What the stepper on the Ingredients heading reads.
///
/// Scoped, because the nutrition summary above says the same phrase at a
/// smaller size — "10 servings · 613 kcal each known" — and that is not a
/// second copy of this control, it is a sentence that happens to start
/// with the same two words.
String servingsOnHeading(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byType(ScaleControl),
        matching: find.textContaining('servings'),
      ),
    )
    .first
    .data!;

void main() {
  group('the action row (templates, §6.1)', () {
    testWidgets('cooking is the filled one, the errands are words', (
      WidgetTester tester,
    ) async {
      // Three equal outlined buttons made three different jobs look like
      // one choice between three. Cooking is the thing; planning and
      // shopping are errands you run against it.
      //
      // At board B's own size. Four actions need about 600 points
      // between them: B's reader is 820 of its 1536 and has the room,
      // a 1200pt window's reader is 585 after its gutters and does not,
      // and a phone is nowhere near — see the stacking test below.
      await openStew(tester, size: const Size(1536, 1024));

      expect(
        find.widgetWithText(FilledButton, 'Start cooking'),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextButton, 'Plan'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Shop'), findsOneWidget);
      // The template draws three actions and Hearth has four. Shop stays:
      // it is the only door from a recipe to the shopping list.
      expect(find.widgetWithText(OutlinedButton, 'Shop'), findsNothing);
    });

    testWidgets('stacked, the errands are buttons again', (
      WidgetTester tester,
    ) async {
      // A bare word across the full width of a phone does not read as
      // something to press, so where the row cannot fit, the actions are
      // buttons again. A phone is already too narrow for four of them —
      // this one turns the text up as well, which is the other way the
      // row runs out of room.
      // A short name, so the library row it is opened from is still on
      // the screen at three times the text.
      await openStew(
        tester,
        textScale: 3,
        recipe: aRecipe(
          id: 'r-short',
          title: 'Stew',
          servings: 4,
          ingredients: <RecipeIngredient>[
            anIngredient('beans', amount: 2, unit: Units.can),
          ],
          steps: <RecipeStep>[aStep('Cook it.')],
        ),
      );
      // Scrolled to, not just looked for: at three times the text the
      // title alone fills the screen, so the row below it has not been
      // built yet and a finder would report it missing.
      await tester.scrollUntilVisible(find.text('Plan'), 200);
      await pumpFrames(tester);

      expect(find.widgetWithText(OutlinedButton, 'Plan'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Plan'), findsNothing);
    });

    testWidgets('an eaten-out meal is only ever planned', (
      WidgetTester tester,
    ) async {
      await openStew(
        tester,
        recipe: aRecipe(
          id: 'r-out',
          title: 'Burrito bowl',
          kind: RecipeKind.eatenOut,
        ),
      );

      expect(find.text('Start cooking'), findsNothing);
      expect(find.text('Shop'), findsNothing);
      expect(find.text('Plan'), findsWidgets);
    });
  });

  group('the ingredients heading', () {
    testWidgets('an ungrouped recipe names its list', (
      WidgetTester tester,
    ) async {
      // It used to simply start. That was defensible while nothing sat
      // beside it, and the stepper now does.
      await openStew(tester);
      expect(find.text('Ingredients'), findsOneWidget);
    });

    testWidgets('and carries the yield and its two steps', (
      WidgetTester tester,
    ) async {
      await openStew(tester);

      expect(servingsOnHeading(tester), '10 servings');
      expect(find.byTooltip('One more serving'), findsOneWidget);
      expect(find.byTooltip('One fewer serving'), findsOneWidget);
    });

    testWidgets('the card it replaced is gone', (WidgetTester tester) async {
      // A bordered block between the nutrition and the ingredients it
      // scales: the reader had to go past the control to reach the list
      // it changes. The control is on that list's heading now, so there
      // must not be a second one.
      await openStew(tester);
      expect(find.byType(ScaleControl), findsOneWidget);
      expect(find.text('Makes'), findsNothing);
    });

    testWidgets('stepping it scales the amounts below', (
      WidgetTester tester,
    ) async {
      await openStew(tester, recipe: stew(servings: 2));
      expect(find.textContaining('3 lb'), findsOneWidget);

      await tester.tap(find.byTooltip('One more serving'));
      await pumpFrames(tester, frames: 12);

      expect(servingsOnHeading(tester), '3 servings');
      expect(find.textContaining('3 lb'), findsNothing);
      expect(find.textContaining('4.5 lb'), findsOneWidget);
    });

    testWidgets('the one-tap multipliers survived the card', (
      WidgetTester tester,
    ) async {
      // They earn their line: doubling a ten-serving recipe is one tap
      // here and ten on the stepper.
      await openStew(tester);
      expect(find.byType(ScaleShortcuts), findsOneWidget);

      await tester.tap(find.text('2×'));
      await pumpFrames(tester, frames: 12);

      expect(servingsOnHeading(tester), '20 servings');
      expect(find.text('Reset'), findsOneWidget);
    });

    testWidgets('a recipe with no yield gets no stepper', (
      WidgetTester tester,
    ) async {
      // You cannot scale a thing to a yield it does not have, and the
      // scaler says so by throwing.
      await openStew(tester, recipe: stew(servings: 0));

      expect(find.text('Ingredients'), findsOneWidget);
      expect(find.byType(ScaleControl), findsNothing);
      expect(find.byType(ScaleShortcuts), findsNothing);
    });
  });

  group('the amounts column', () {
    testWidgets('every line carries a rule under it', (
      WidgetTester tester,
    ) async {
      // What makes the amounts read as a column rather than as words that
      // happen to start in the same place — and in a kitchen, what stops
      // the eye sliding a row while your hands are busy.
      await openStew(tester);

      final Iterable<Container> ruled = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (Container c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).border is Border &&
                ((c.decoration! as BoxDecoration).border! as Border)
                        .bottom
                        .width >
                    0,
          );
      expect(ruled.length, greaterThanOrEqualTo(2));
    });
  });
}
