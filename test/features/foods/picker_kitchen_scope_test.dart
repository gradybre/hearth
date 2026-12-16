import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/features/foods/food_picker.dart';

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
/// The first fix was a split rather than a filter: the other kitchen stayed
/// reachable under a heading, once the search asked for it. Brendan's call on
/// 2026-12-15 went further — restaurant foods leave ingredient matching
/// entirely. Keeping a bowl's component one search away mostly kept it one
/// mistaken tap away.
///
/// Two things survive that, and both are tested below. A line already matched
/// to a menu item keeps it and keeps showing it, because scoping what is
/// *offered* is not permission to overrule a decision already made. And a
/// meal you ordered still reaches your own foods: that is not ingredient
/// matching, and somebody eating out may genuinely have had something of
/// their own alongside it.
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

  /// Opens the sheet directly, for the cases the editor route cannot set up:
  /// a line that already carries a food, and the eaten-out direction.
  Future<void> openPickerDirect(
    WidgetTester tester, {
    required List<Food> foods,
    String? currentFoodId,
    RecipeKind? kind,
  }) async {
    await pumpHearthApp(tester, foods: foods);
    final BuildContext context = tester.element(find.byType(Scaffold).first);
    unawaited(
      showFoodPicker(
        context,
        ingredientName: 'chicken',
        currentFoodId: currentFoodId,
        kind: kind,
      ),
    );
    await pumpFrames(tester, frames: 12);
  }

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

  testWidgets('and it is not offered under a heading either', (
    WidgetTester tester,
  ) async {
    await openIngredientPicker(
      tester,
      ingredientLine: '1 lb chicken',
      ingredientName: 'chicken',
      foods: <Food>[ownChicken(), menuChicken()],
    );

    expect(find.text('From a restaurant menu'), findsNothing);
    expect(elsewhere('food-menu'), findsNothing);
    expect(
      find.textContaining('Choose one only if that is really the ingredient'),
      findsNothing,
    );
  });

  testWidgets('a line already matched to a menu item keeps it, and shows it', (
    WidgetTester tester,
  ) async {
    // The guarantee that makes removing the list safe. Somebody matched this
    // on purpose — through the old heading, or before the rule existed — and
    // a list that stops offering a food must not also stop admitting the one
    // already chosen. That would leave the line looking unmatched and invite
    // overwriting a deliberate decision.
    await openPickerDirect(
      tester,
      foods: <Food>[ownChicken(), menuChicken()],
      currentFoodId: 'food-menu',
      kind: RecipeKind.cooked,
    );

    expect(option('food-menu'), findsOneWidget);
    expect(elsewhere('food-menu'), findsNothing);
    expect(find.text('From a restaurant menu'), findsNothing);
  });

  testWidgets('a meal you ordered still reaches your own foods', (
    WidgetTester tester,
  ) async {
    // The other direction is untouched: this is not ingredient matching, and
    // removing it would strand somebody logging a restaurant meal they ate
    // something of their own beside.
    await openPickerDirect(
      tester,
      foods: <Food>[ownChicken(), menuChicken()],
      kind: RecipeKind.eatenOut,
    );

    await tester.enterText(
      find.byWidgetPredicate(
        (Widget w) =>
            w is TextField &&
            (w.decoration?.hintText ?? '').startsWith('Search'),
      ),
      'chicken',
    );
    await pumpFrames(tester);
    await reveal(tester, elsewhere('food-own'));

    expect(find.text('From your own foods'), findsOneWidget);
    expect(elsewhere('food-own'), findsOneWidget);
  });

  testWidgets('searching its own name does not summon it back', (
    WidgetTester tester,
  ) async {
    // It used to appear exactly here, which was the whole point of the
    // split. Asking for it by name is the strongest version of the old
    // trigger, so this is where a regression would show first.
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
      'grilled chicken',
    );
    await pumpFrames(tester);

    expect(find.text('From a restaurant menu'), findsNothing);
    expect(elsewhere('food-menu'), findsNothing);
    expect(option('food-menu'), findsNothing);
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
