import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';
import '../recipes/ingredient_capture_test.dart' show openIngredientPicker;

/// A recipe is matched against the kitchen it came out of — in the picker too
/// (review F03, spec §5.2).
///
/// `IngredientMatcher.matchable` has always kept the two sets apart, and its
/// own doc said the picker was deliberately left unfiltered because that rule
/// "decides what is picked *for* you". What that meant on screen: a recipe
/// you cook offered Chipotle's Chicken, Cheese, Sour Cream and Romaine among
/// the ordinary options, ranked only on how well the words matched — and a
/// bowl's component is not a thing you cook with.
///
/// The fix is a split, not a filter. Choosing by hand is the override that has
/// to keep working, and a line somebody deliberately matched to a menu item
/// must stay matched. So the other kitchen is still there, under a heading
/// that says what it is, and only when the search has asked for it.
void main() {
  /// The picker is a lazy `ListView`, so an option below the fold is never
  /// built and `find` cannot see it. Everything here that looks past the
  /// first screenful has to scroll first.
  Future<void> reveal(WidgetTester tester, Finder target) async {
    final Finder list = find
        .descendant(
          of: find.byKey(const Key('ingredient-food-picker-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      target,
      250,
      scrollable: list,
      maxScrolls: 25,
    );
    await pumpFrames(tester);
  }

  Food ownChicken() =>
      aFoodPer100g('Chicken breast', id: 'food-own', kcal: 165, protein: 31);

  Food menuChicken() => aFood(
    'Grilled chicken',
    id: 'food-menu',
    brand: 'Chipotle',
    source: FoodSource.restaurant,
  );

  Finder option(String id) => find.byKey(Key('picker-option-$id'));
  Finder elsewhere(String id) => find.byKey(Key('picker-elsewhere-$id'));

  testWidgets('a menu item is not one of your foods for a recipe you cook', (
    WidgetTester tester,
  ) async {
    await openIngredientPicker(
      tester,
      ingredientLine: '1 lb chicken',
      ingredientName: 'chicken',
      foods: <Food>[ownChicken(), menuChicken()],
    );

    expect(option('food-own'), findsOneWidget);
    // The whole finding: it used to be here, indistinguishable from a food
    // you own.
    expect(option('food-menu'), findsNothing);
  });

  testWidgets('it is reachable under a heading that says whose it is', (
    WidgetTester tester,
  ) async {
    await openIngredientPicker(
      tester,
      ingredientLine: '1 lb chicken',
      ingredientName: 'chicken',
      foods: <Food>[ownChicken(), menuChicken()],
    );

    await reveal(tester, elsewhere('food-menu'));

    expect(find.text('From a restaurant menu'), findsOneWidget);
    expect(elsewhere('food-menu'), findsOneWidget);
    expect(
      find.textContaining('Choose one only if that is really the ingredient'),
      findsOneWidget,
    );
  });

  testWidgets('choosing it by hand attaches it, and it stays chosen', (
    WidgetTester tester,
  ) async {
    await openIngredientPicker(
      tester,
      ingredientLine: '1 lb chicken',
      ingredientName: 'chicken',
      foods: <Food>[ownChicken(), menuChicken()],
    );

    await reveal(tester, elsewhere('food-menu'));
    await tester.tap(elsewhere('food-menu'));
    // Enough frames for the sheet to finish leaving, so what follows is the
    // editor underneath and not the sheet still on top of it.
    await pumpFrames(tester, frames: 20);
    expect(find.text('From a restaurant menu'), findsNothing);

    // Open the same line again. The food is now in the main list, not back
    // under the heading: reopening must not undo the decision a little more
    // each visit — the defect `_withCurrentFirst` exists to prevent, arriving
    // by another door.
    await tester.tap(find.text('chicken').first);
    await pumpFrames(tester);

    expect(option('food-menu'), findsOneWidget);
    expect(elsewhere('food-menu'), findsNothing);
  });

  testWidgets('the other kitchen waits until the search asks for it', (
    WidgetTester tester,
  ) async {
    await openIngredientPicker(
      tester,
      ingredientLine: '1 lb chicken',
      ingredientName: 'chicken',
      foods: <Food>[ownChicken(), menuChicken()],
    );

    await tester.enterText(
      find.byWidgetPredicate(
        (Widget w) =>
            w is TextField && w.decoration?.hintText == 'Search your foods',
      ),
      'beans',
    );
    await pumpFrames(tester);

    expect(find.text('From a restaurant menu'), findsNothing);
    expect(elsewhere('food-menu'), findsNothing);
  });

  testWidgets('no heading where there is no other kitchen to offer', (
    WidgetTester tester,
  ) async {
    await openIngredientPicker(
      tester,
      ingredientLine: '1 lb chicken',
      ingredientName: 'chicken',
      foods: <Food>[ownChicken()],
    );

    expect(find.text('From a restaurant menu'), findsNothing);
  });
}
