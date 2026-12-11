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
import 'gallery.dart';

/// Phase 3's four new or rebuilt surfaces, as pictures.
///
/// A finder says a word is on the screen. These say whether the screen reads
/// — whether the method you are choosing between is legible before you pick
/// it, whether the two kinds of matching preference look like two different
/// things, and whether either survives a small phone at three times the text.
void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  Future<void> openApp(WidgetTester tester, Scene scene) async {
    await pumpHearthApp(
      tester,
      size: scene.size,
      brightness: scene.brightness,
      textScale: scene.textScale,
      recipes: <Recipe>[
        aRecipe(id: 'r-chili', title: 'Black bean chili', servings: 4),
        aRecipe(
          id: 'r-bowl',
          title: 'Chipotle burrito bowl',
          servings: 1,
          kind: RecipeKind.eatenOut,
        ),
      ],
      foods: <Food>[
        aFood(
          'Black beans',
          id: 'f-beans',
          brand: 'Everyday Pantry',
          isDefault: true,
          servingOptions: <ServingOption>[
            aServing(
              amount: 100,
              unit: Units.gram,
              macros: const Macros(kcal: 91, proteinG: 6),
            ),
          ],
        ),
        aFood(
          'Whole milk',
          id: 'f-milk-whole',
          isDefault: true,
          servingOptions: <ServingOption>[
            aServing(
              amount: 100,
              unit: Units.gram,
              macros: const Macros(kcal: 61),
            ),
          ],
        ),
        aFood(
          '2% milk',
          id: 'f-milk-2',
          isDefault: true,
          servingOptions: <ServingOption>[
            aServing(
              amount: 100,
              unit: Units.gram,
              macros: const Macros(kcal: 50),
            ),
          ],
        ),
      ],
    );
    await pumpFrames(tester, frames: 12);
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's11-add-recipe-methods'),
    Scene(name: 's11-add-recipe-methods-dark', brightness: Brightness.dark),
    Scene(
      name: 's11-add-recipe-methods-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: the method is chosen before the fields', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await tester.tap(tabFor('/recipes'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.text('Add'));
      await pumpFrames(tester, frames: 12);

      expect(find.text('Add a recipe'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's22-recipe-library-halves'),
    Scene(
      name: 's22-recipe-library-halves-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: both halves are named', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await tester.tap(tabFor('/recipes'));
      await pumpFrames(tester, frames: 12);

      expect(find.text('Restaurant orders'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's24-matching-preferences'),
    Scene(name: 's24-matching-preferences-dark', brightness: Brightness.dark),
    Scene(
      name: 's24-matching-preferences-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: two kinds of preference, side by side', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await tester.tap(tabFor('/foods'));
      await pumpFrames(tester, frames: 12);
      await tester.tap(find.byIcon(Icons.more_vert));
      await pumpFrames(tester, frames: 12);
      await tester.ensureVisible(find.text('Household preferences'));
      await tester.tap(find.text('Household preferences'));
      await pumpFrames(tester, frames: 16);

      // The screen's own title, not the note below it: at three times the
      // text on a 320pt phone the note is below the fold, and what the
      // picture is of is the top of the screen either way.
      expect(find.text('Household preferences'), findsWidgets);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }
}
