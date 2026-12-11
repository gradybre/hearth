@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';
import '../support/swept_surfaces.dart';
import 'gallery.dart';

/// Phase 4's restaurant stages, as pictures.
///
/// A finder says a word is on the screen. These say whether the three stages
/// read as three — whether it is obvious, at the item stage, that there are
/// two things you can do and which one a tap does; whether the order review
/// reads as a receipt rather than a recipe; and whether either survives a
/// small phone at three times the text.
void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  Food item(
    String name, {
    required String restaurant,
    String? section,
    int? order,
    Macros macros = const Macros(kcal: 250, proteinG: 13, carbG: 11, fatG: 17),
  }) => aFood(
    name,
    id:
        'f-${restaurant.toLowerCase()}-'
        '${name.toLowerCase().replaceAll(' ', '-')}',
    brand: restaurant,
    source: FoodSource.restaurant,
    menuGroup: section,
    menuOrder: order,
    servingOptions: <ServingOption>[
      aServing(amount: 4, unit: Units.ounce, macros: macros),
    ],
  );

  Future<void> openApp(WidgetTester tester, Scene scene) async {
    await pumpHearthApp(
      tester,
      size: scene.size,
      brightness: scene.brightness,
      textScale: scene.textScale,
      recipes: <Recipe>[
        aRecipe(
          id: 'r-usual',
          title: 'Tuesday box',
          servings: 1,
          kind: RecipeKind.eatenOut,
          notes: 'Freddys',
          ingredients: <RecipeIngredient>[
            anIngredient('Nuggets', foodId: 'f-freddys-nuggets'),
            anIngredient('Fries', foodId: 'f-freddys-fries'),
          ],
        ),
      ],
      foods: <Food>[
        item('Nuggets', restaurant: 'Freddys', section: 'Mains', order: 0),
        item(
          'Fries',
          restaurant: 'Freddys',
          section: 'Sides',
          order: 1,
          macros: const Macros(kcal: 320, carbG: 41, fatG: 15),
        ),
        item(
          'Shake',
          restaurant: 'Freddys',
          section: 'Sides',
          order: 2,
          macros: const Macros(kcal: 560, carbG: 72, fatG: 24),
        ),
        item('Falafel', restaurant: 'Cava'),
      ],
    );
    await pumpFrames(tester, frames: 12);
    await tester.tap(tabFor('/recipes'));
    await pumpFrames(tester, frames: 12);
  }

  Future<void> openRestaurants(WidgetTester tester) async {
    // Via the harness, because at three times the text on a 320pt phone the
    // fifth way in is not even built.
    await addRecipeVia(tester, 'Build what you ordered');
    await pumpFrames(tester, frames: 16);
  }

  /// Reveals [target] and taps it, scrolling to it where it is past the fold.
  ///
  /// The screen's own list, chosen the way the restaurant sweeps choose it:
  /// the last `ListView` where there is one, because its scrollable moves
  /// the page rather than one line inside a text field — and the last
  /// `Scrollable` otherwise, because the recipe library is a
  /// `CustomScrollView` and has no `ListView` at all. On a 320pt phone at
  /// three times the text almost everything is past the fold.
  Future<void> reach(WidgetTester tester, Finder target) async {
    final bool hasList = find.byType(ListView).evaluate().isNotEmpty;
    final int scrollers = find.byType(Scrollable).evaluate().length;
    final bool needsScroll =
        target.evaluate().isEmpty || target.hitTestable().evaluate().isEmpty;
    if (needsScroll && (hasList || scrollers > 0)) {
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: hasList
            ? find
                  .descendant(
                    of: find.byType(ListView).last,
                    matching: find.byType(Scrollable),
                  )
                  .first
            : find.byType(Scrollable).at(scrollers - 1),
        maxScrolls: 60,
      );
      await pumpFrames(tester);
      // `scrollUntilVisible` stops as soon as the target is *built*, which
      // on this stage leaves it under the pinned summary bar — built,
      // on screen, and not tappable. A few more points clear it.
      for (int tries = 0; tries < 3; tries++) {
        if (target.evaluate().isEmpty ||
            target.hitTestable().evaluate().isNotEmpty) {
          break;
        }
        await tester.drag(find.byType(ListView).last, const Offset(0, -60));
        await pumpFrames(tester);
      }
    }
    await tester.tap(target);
    await pumpFrames(tester, frames: 16);
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's17-restaurant-first'),
    Scene(name: 's17-restaurant-first-dark', brightness: Brightness.dark),
    Scene(
      name: 's17-restaurant-first-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: where before what', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await openRestaurants(tester);

      expect(find.byKey(const Key('restaurant-list')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's18-restaurant-items'),
    Scene(name: 's18-restaurant-items-dark', brightness: Brightness.dark),
    Scene(
      name: 's18-restaurant-items-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: two routes, both named', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await openRestaurants(tester);
      await reach(tester, find.text('Freddys'));

      expect(find.byKey(const Key('restaurant-items')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's20-order-review', size: Size(390, 1000)),
    Scene(
      name: 's20-order-review-dark',
      size: Size(390, 1000),
      brightness: Brightness.dark,
    ),
    Scene(
      name: 's20-order-review-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: a receipt, not a recipe', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await openRestaurants(tester);
      await openRestaurantBuilder(tester, 'Freddys');
      await reach(tester, find.text('Nuggets'));
      // One item at three times the text: a 320pt window holds two menu
      // rows and the summary bar, so reaching a second one scrolls the
      // first out of the picture the scene is of.
      if (scene.textScale == 1) await reach(tester, find.text('Fries'));
      await reach(tester, find.text('Review order'));

      expect(find.text('Your order'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's36-saved-orders'),
    Scene(name: 's36-saved-orders-dark', brightness: Brightness.dark),
    Scene(
      name: 's36-saved-orders-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: the household\'s orders, grouped', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await reach(
        tester,
        find.byKey(const Key('recipe-scope-Restaurant orders')),
      );

      // Brought into frame rather than assumed: the library's own heading
      // is shorter now that a screen title stops growing at 1.6x, so the
      // scope chip no longer scrolls the groups up behind it.
      await SweepTools(tester)
          .bring(find.byKey(const Key('orders-at-Freddys')));
      expect(find.byKey(const Key('orders-at-Freddys')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's28-add-menu-information', size: Size(390, 1000)),
    Scene(
      name: 's28-add-menu-information-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: what it is for, before the box', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await openRestaurants(tester);
      // The door is under the restaurant list, not inside a chain's menu.
      await reach(
        tester,
        find.text('Restaurant missing? Add menu information'),
      );

      expect(find.text('Add menu information'), findsWidgets);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }
}
