import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// The picker says which library it is showing (S16; review F03).
///
/// Phase 1 scoped this list: a recipe you cook no longer offers Chipotle's
/// Chicken among the ordinary options. It said nothing about having done so,
/// and a scoped list that does not announce its scope reads as the whole
/// library with things missing from it — which is how somebody concludes a
/// food they own has been lost, and enters it a second time.
void main() {
  Future<void> openPickerFor(
    WidgetTester tester, {
    required String line,
    required String name,
    List<Food> foods = const <Food>[],
  }) async {
    await pumpHearthApp(tester, foods: foods);
    await addRecipeVia(tester, 'Write or paste a recipe');
    await pumpFrames(tester);
    await tester.enterText(
      find.byWidgetPredicate(
        (Widget w) =>
            w is TextField &&
            (w.decoration?.hintText ?? '').startsWith('2 tbsp olive oil'),
      ),
      line,
    );
    await pumpFrames(tester, frames: 12);
    await tester.tap(find.text(name));
    await pumpFrames(tester);
  }

  testWidgets('a recipe you cook is told it is seeing household foods', (
    WidgetTester tester,
  ) async {
    await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: <Food>[
        aFoodPer100g('Black beans', id: 'food-beans', kcal: 91, protein: 6),
      ],
    );

    expect(find.text('AT HOME FOODS ONLY'), findsOneWidget);
    expect(find.text('Your household foods'), findsOneWidget);
    // And the words are not the only carrier: the heading is a heading, in a
    // sheet whose other text is body and metadata (§6.3's never-colour-alone
    // applied to a scope rather than a status).
    expect(find.text("This restaurant's menu"), findsNothing);
  });

  testWidgets('and the capture methods sit under the foods, not over them', (
    WidgetTester tester,
  ) async {
    // Review F18. Three buttons between the search box and the first result
    // made the commonest outcome — the food is already here — the thing you
    // had to read past.
    await openPickerFor(
      tester,
      line: '100 g black beans',
      name: 'black beans',
      foods: <Food>[
        aFoodPer100g('Black beans', id: 'food-beans', kcal: 91, protein: 6),
      ],
    );

    final double option = tester
        .getTopLeft(find.byKey(const Key('picker-option-food-beans')))
        .dy;
    final Finder capture = find.text("Can't find your food?");
    // Both are on screen with one food in the library, so this compares two
    // positions taken at the same scroll offset.
    expect(capture, findsOneWidget);
    expect(
      option,
      lessThan(tester.getTopLeft(capture).dy),
      reason: 'the ways to make a food come before the foods themselves',
    );
  });
}
