import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/unit.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// One answer to "does this food answer what I typed" (review F07).
///
/// There were four implementations, and the log sheet had the worst of them:
/// `f.name.toLowerCase().contains(needle)`. No brand, so a Chipotle bowl
/// could not be found by typing "chipotle" — a restaurant row was reachable
/// only by its own item name. One direction and character-wise, so a food
/// saved as "Potato, sweet, raw" was invisible to "sweet potato".
///
/// All of that on the screen where logging speed is actually decided, and
/// where a miss costs you retyping the food by hand. The library screen's
/// predicate already had the reasoning worked out; it just lived there.
void main() {
  Food restaurantBowl() => aFood(
    'Burrito bowl',
    id: 'f-bowl',
    brand: 'Chipotle',
    source: FoodSource.restaurant,
    servingOptions: <ServingOption>[
      aServing(
        amount: 1,
        unit: Units.piece,
        macros: const Macros(kcal: 640, proteinG: 40),
      ),
    ],
  );

  Food awkwardlyNamed() => aFood(
    'Potato, sweet, raw',
    id: 'f-sweet',
    servingOptions: <ServingOption>[
      aServing(
        amount: 100,
        unit: Units.gram,
        macros: const Macros(kcal: 86, proteinG: 2),
      ),
    ],
  );

  Future<void> openLogSheet(
    WidgetTester tester, {
    required List<Food> foods,
  }) async {
    await pumpHearthApp(tester, foods: foods);
    await tester.tap(find.text('Diary').last);
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.byTooltip('Add to breakfast').first);
    await pumpFrames(tester, frames: 12);
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(
      find.byWidgetPredicate(
        (Widget w) =>
            w is TextField &&
            w.decoration?.hintText == 'Search recipes and foods',
      ),
      text,
    );
    await pumpFrames(tester, frames: 12);
  }

  testWidgets('a restaurant row is findable by the restaurant', (
    WidgetTester tester,
  ) async {
    await openLogSheet(tester, foods: <Food>[restaurantBowl()]);
    await search(tester, 'chipotle');

    expect(find.text('Burrito bowl'), findsWidgets);
  });

  testWidgets('and still by its own name', (WidgetTester tester) async {
    await openLogSheet(tester, foods: <Food>[restaurantBowl()]);
    await search(tester, 'burrito');

    expect(find.text('Burrito bowl'), findsWidgets);
  });

  testWidgets('typed words need not be adjacent or in order', (
    WidgetTester tester,
  ) async {
    await openLogSheet(tester, foods: <Food>[awkwardlyNamed()]);
    await search(tester, 'sweet potato');

    expect(find.text('Potato, sweet, raw'), findsWidgets);
  });

  testWidgets('a food that answers nothing typed is not offered', (
    WidgetTester tester,
  ) async {
    await openLogSheet(tester, foods: <Food>[restaurantBowl()]);
    await search(tester, 'oatmeal');

    expect(find.text('Burrito bowl'), findsNothing);
  });

  testWidgets('a short saved name does not answer any longer word', (
    WidgetTester tester,
  ) async {
    // The backwards direction, kept whole-word: "Tea" must not answer
    // "steak", nor "Oat" answer "goat".
    await openLogSheet(
      tester,
      foods: <Food>[
        aFood(
          'Tea',
          id: 'f-tea',
          servingOptions: <ServingOption>[
            aServing(
              amount: 1,
              unit: Units.piece,
              macros: const Macros(kcal: 2),
            ),
          ],
        ),
      ],
    );
    await search(tester, 'steak');

    expect(find.text('Tea'), findsNothing);
  });
}
