import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/local/hearth_database.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// The restaurant flow asks where before it asks what (S17–S20).
///
/// It used to open on every chain's every item at once and end, whatever you
/// picked, in the recipe editor — so a box of nuggets wanted a yield, a prep
/// time and cooking steps, and the only way to log one was to invent a
/// recipe for it (review F15, F16). Three stages now: which restaurant, then
/// either one item logged as itself or an order composed of several, and an
/// order ends on a review that asks only what an order answers.
void main() {
  Food item(
    String name, {
    required String restaurant,
    String? section,
    int? order,
    Macros macros = const Macros(kcal: 180, proteinG: 32),
  }) => aFood(
    name,
    id:
        'f-${restaurant.toLowerCase().replaceAll(' ', '-')}-'
        '${name.toLowerCase().replaceAll(' ', '-')}',
    brand: restaurant,
    source: FoodSource.restaurant,
    menuGroup: section,
    menuOrder: order,
    servingOptions: <ServingOption>[
      aServing(amount: 4, unit: Units.ounce, macros: macros),
    ],
  );

  List<Food> twoMenus() => <Food>[
    item('Nuggets', restaurant: 'Freddys', section: 'Mains', order: 0),
    item('Fries', restaurant: 'Freddys', section: 'Sides', order: 1),
    item('Falafel', restaurant: 'Cava'),
  ];

  Future<void> openRestaurants(WidgetTester tester) async {
    await tester.tap(find.text('Recipes').last);
    await pumpFrames(tester);
    await addRecipeVia(tester, 'Build what you ordered');
    await pumpFrames(tester, frames: 12);
  }

  group('choosing where (S17)', () {
    testWidgets('the first stage is restaurants, not items', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(tester, foods: twoMenus());
      await openRestaurants(tester);

      expect(find.byKey(const Key('restaurant-list')), findsOneWidget);
      expect(find.text('Freddys'), findsOneWidget);
      expect(find.text('Cava'), findsOneWidget);
      // Nobody's menu is open yet, so nobody's items are on screen.
      expect(find.text('Nuggets'), findsNothing);
      expect(find.text('Falafel'), findsNothing);
    });

    testWidgets('and then only the chosen chain', (WidgetTester tester) async {
      await pumpHearthApp(tester, foods: twoMenus());
      await openRestaurants(tester);
      await tester.tap(find.text('Freddys'));
      await pumpFrames(tester, frames: 12);

      expect(find.byKey(const Key('restaurant-items')), findsOneWidget);
      expect(find.text('Nuggets'), findsOneWidget);
      expect(find.text('Fries'), findsOneWidget);
      expect(find.text('Falafel'), findsNothing);
    });
  });

  group('logging one item (S18, review F15)', () {
    testWidgets('a menu item is logged as itself, with no recipe', (
      WidgetTester tester,
    ) async {
      // The whole point of the stage. A box of nuggets is a food, and the
      // recipe editor had no question about it worth asking.
      final HearthDatabase db = await pumpHearthApp(
        tester,
        foods: twoMenus(),
        size: const Size(390, 1200),
      );
      await openRestaurants(tester);
      await tester.tap(find.text('Freddys'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text('Nuggets'));
      await pumpFrames(tester, frames: 12);

      // The stage says what this route does before it is taken, which is
      // the difference between the two ways out of here.
      expect(find.text('Log this item directly'), findsOneWidget);
      expect(find.textContaining('No recipe to name or save'), findsOneWidget);

      await tester.tap(find.byKey(const Key('restaurant-review-item')));
      await pumpFrames(tester, frames: 24);

      // Opened from the Recipes tab, so no day and meal travelled with it:
      // the same sheet that asks for a library usual's destination asks for
      // this one's.
      expect(find.text('Which day and meal?'), findsOneWidget);
      await tester.tap(find.text('Dinner'));
      await pumpFrames(tester);
      await tester.tap(find.text('Review portion'));
      await pumpFrames(tester, frames: 24);

      // The portion sheet, saying what it will and will not do. Inside a
      // sheet, so the note is scrolled to rather than assumed on screen.
      final Finder note = find.textContaining('No recipe will be created');
      if (note.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          note,
          200,
          scrollable: find.byType(Scrollable).last,
          maxScrolls: 40,
        );
        await pumpFrames(tester);
      }
      expect(
        note,
        findsOneWidget,
        reason: 'the direct item route does not say it is direct',
      );
      // And it says where the item came from, which is the only thing that
      // distinguishes a chain's nuggets from a packet of them (S29).
      expect(find.text('Freddys'), findsWidgets);
      // Nothing written by arriving here (CLAUDE.md rule 4).
      expect(await db.select(db.recipes).get(), isEmpty);
      expect(await db.select(db.mealPlanEntries).get(), isEmpty);
    });
  });

  group('reviewing an order (S20)', () {
    testWidgets('it names the restaurant and the whole order', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        foods: twoMenus(),
        size: const Size(390, 1400),
      );
      await openRestaurants(tester);
      await openRestaurantBuilder(tester, 'Freddys');
      await tester.tap(find.text('Nuggets'));
      await tester.tap(find.text('Fries'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text('Review order'));
      await pumpFrames(tester, frames: 20);

      expect(find.text('Your order'), findsOneWidget);
      expect(find.text('Freddys'), findsWidgets);
      // One whole order, not a per-serving figure: an order has one size,
      // and the portion of it that was eaten is a separate question (S20).
      expect(find.text('ONE WHOLE ORDER'), findsOneWidget);
      expect(find.text('360 calories'), findsOneWidget);
    });

    testWidgets('and "Edit components" goes back with the picks intact', (
      WidgetTester tester,
    ) async {
      // The review is a step in the build, not a destination: going back to
      // change what was ordered must not throw the order away.
      final HearthDatabase db = await pumpHearthApp(
        tester,
        foods: twoMenus(),
        size: const Size(390, 1400),
      );
      await openRestaurants(tester);
      await openRestaurantBuilder(tester, 'Freddys');
      await tester.tap(find.text('Nuggets'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text('Review order'));
      await pumpFrames(tester, frames: 20);

      await tester.tap(find.byKey(const Key('edit-components')));
      await pumpFrames(tester, frames: 20);

      expect(find.byKey(const Key('restaurant-build-order')), findsNothing);
      expect(find.textContaining('1 item ·'), findsOneWidget);
      expect(await db.select(db.recipes).get(), isEmpty);
    });
  });

  group('saved orders (S36)', () {
    Recipe usual(String title, {required String restaurant, String? id}) =>
        aRecipe(
          id: id ?? 't-${title.toLowerCase().replaceAll(' ', '-')}',
          title: title,
          servings: 1,
          kind: RecipeKind.eatenOut,
          notes: restaurant,
          ingredients: <RecipeIngredient>[
            anIngredient('Nuggets', foodId: 'f-freddys-nuggets'),
          ],
        );

    testWidgets('the library half groups them by restaurant', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        foods: twoMenus(),
        recipes: <Recipe>[
          usual('Tuesday box', restaurant: 'Freddys'),
          usual('Lunch bowl', restaurant: 'Cava', id: 't-bowl'),
        ],
        size: const Size(390, 1600),
      );
      await tester.tap(find.text('Recipes').last);
      await pumpFrames(tester);
      await tester.tap(find.byKey(const Key('recipe-scope-Restaurant orders')));
      await pumpFrames(tester, frames: 16);

      expect(find.byKey(const Key('orders-at-Cava')), findsOneWidget);
      expect(find.byKey(const Key('orders-at-Freddys')), findsOneWidget);
      expect(find.text('Tuesday box'), findsOneWidget);
      expect(find.text('Lunch bowl'), findsOneWidget);
      // Each one offers the three things you can do with a saved order.
      expect(find.byKey(const Key('usual-log-t-tuesday-box')), findsOneWidget);
      expect(
        find.byKey(const Key('usual-customize-t-tuesday-box')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('usual-details-t-tuesday-box')),
        findsOneWidget,
      );
    });

    testWidgets('and an order with no restaurant recorded still appears', (
      WidgetTester tester,
    ) async {
      // A venue lives in the notes and nowhere else, so an order saved
      // before the builder existed can have none. Grouped by restaurant and
      // dropped for want of one, it would be in the database and on no
      // screen at all.
      await pumpHearthApp(
        tester,
        foods: twoMenus(),
        recipes: <Recipe>[
          aRecipe(
            id: 't-orphan',
            title: 'That place downtown',
            servings: 1,
            kind: RecipeKind.eatenOut,
          ),
        ],
        size: const Size(390, 1200),
      );
      await tester.tap(find.text('Recipes').last);
      await pumpFrames(tester);
      await tester.tap(find.byKey(const Key('recipe-scope-Restaurant orders')));
      await pumpFrames(tester, frames: 16);

      expect(find.text('That place downtown'), findsOneWidget);
      expect(find.text('No restaurant recorded'), findsOneWidget);
    });
  });
}
