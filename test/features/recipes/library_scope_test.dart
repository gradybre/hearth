import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/recipe.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// Which half of the library you are in (S22; spec §5.2; review F18).
///
/// "Eaten out" used to be a filter chip two taps inside a sheet, and its
/// comment argued that hiding restaurant meals would make the tab lie about
/// what it holds. That was right about a hidden chip. A scope names both
/// halves on screen at once, which is the shape the Foods library already
/// uses — and what it buys is a search field, an empty state and a heading
/// that all know which kind of thing the list is about.
void main() {
  Recipe homemade() =>
      aRecipe(id: 'r-chili', title: 'Black bean chili', servings: 4);

  Recipe eatenOut() => aRecipe(
    id: 'r-bowl',
    title: 'Chipotle bowl',
    servings: 1,
    kind: RecipeKind.eatenOut,
  );

  testWidgets('the library opens on homemade and names the other half', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      recipes: <Recipe>[homemade(), eatenOut()],
    );
    await pumpFrames(tester, frames: 12);

    expect(find.text('Your household collection'), findsOneWidget);
    // Both halves keep their own shape. The chosen one used to be
    // capitalised, which made one choice read as two kinds of thing — a
    // heading and a link — and put the emphasis on the side you were
    // already on. Which half is chosen is carried by weight, colour and
    // the rule beneath it, and the rule is the part that survives a
    // monochrome screen (§6.3).
    expect(find.text('Homemade'), findsOneWidget);
    expect(find.text('Restaurant orders'), findsOneWidget);
    expect(find.text('HOMEMADE'), findsNothing);

    expect(find.text('Black bean chili'), findsOneWidget);
    expect(
      find.text('Chipotle bowl'),
      findsNothing,
      reason: 'a restaurant order is in the other half, not this list',
    );
  });

  testWidgets('and switching shows the other half and nothing else', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      recipes: <Recipe>[homemade(), eatenOut()],
    );
    await pumpFrames(tester, frames: 12);

    await tester.tap(find.byKey(const Key('recipe-scope-Restaurant orders')));
    await pumpFrames(tester, frames: 12);

    expect(find.text('Chipotle bowl'), findsOneWidget);
    expect(find.text('Black bean chili'), findsNothing);
    expect(find.text('Restaurant orders'), findsOneWidget);
    expect(find.text('Homemade'), findsOneWidget);
    // And the shouting does not simply move to the other side.
    expect(find.text('RESTAURANT ORDERS'), findsNothing);
  });

  testWidgets('the search field says which half it searches', (
    WidgetTester tester,
  ) async {
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      recipes: <Recipe>[homemade(), eatenOut()],
    );
    await pumpFrames(tester, frames: 12);

    expect(find.text('Search homemade recipes'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recipe-scope-Restaurant orders')));
    await pumpFrames(tester, frames: 12);

    expect(find.text('Search restaurant orders'), findsOneWidget);
  });

  testWidgets(
    'an empty half offers the full one rather than reading as a bug',
    (WidgetTester tester) async {
      // Somebody who has only ever eaten out opens Recipes and sees an empty
      // homemade list. Clearing the filters would not help — the scope is not
      // one of them — so the empty state has to offer the switch itself.
      await pumpHearthApp(
        tester,
        startTab: 'Recipes',
        recipes: <Recipe>[eatenOut()],
      );
      await pumpFrames(tester, frames: 12);

      expect(find.textContaining('Nothing in homemade'), findsOneWidget);

      await tester.tap(find.byKey(const Key('recipe-scope-other-half')));
      await pumpFrames(tester, frames: 12);

      expect(find.text('Chipotle bowl'), findsOneWidget);
    },
  );

  testWidgets('and clearing the filters leaves you in the half you chose', (
    WidgetTester tester,
  ) async {
    // A scope is where you are, not a narrowing you applied.
    await pumpHearthApp(
      tester,
      startTab: 'Recipes',
      recipes: <Recipe>[homemade(), eatenOut()],
    );
    await pumpFrames(tester, frames: 12);

    await tester.tap(find.byKey(const Key('recipe-scope-Restaurant orders')));
    await pumpFrames(tester, frames: 12);
    await tester.enterText(find.byType(TextField).first, 'nothing at all');
    await pumpFrames(tester, frames: 12);

    expect(find.text('Clear search and filters'), findsOneWidget);
    await tester.tap(find.text('Clear search and filters'));
    await pumpFrames(tester, frames: 12);

    expect(find.text('Chipotle bowl'), findsOneWidget);
    expect(find.text('Black bean chili'), findsNothing);
  });
}
