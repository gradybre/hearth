@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/widgets/recipe_art.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/recipes/recipe_artwork.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';
import 'gallery.dart';

/// One recipe per drawing that has shipped (spec §5.2).
///
/// A picture of the artwork in the place it actually appears — a library
/// row, at the size a library row gives it — rather than in a contact
/// sheet. It is also the check that the drawings are reachable at all: a
/// drawing whose id nothing matches, or whose file never made it into the
/// bundle, shows up here as a row with no picture on it.
///
/// A title per drawing, taken from the drawing's own first keyword.
///
/// Hand-written for the first six and now derived, because the set is a
/// hundred and fifty and a hand-kept list of a hundred and fifty dish
/// names is a hundred and fifty chances for the sheet to stop covering
/// the set without anybody noticing. The first keyword is the plainest
/// name a category has — it is the one the registry leads with — so it
/// doubles as the check that each drawing is still reachable by the
/// obvious word for it.
Map<String, String> get _dishes => <String, String>{
  for (final RecipeArtwork art in kRecipeArtwork) art.id: art.keywords.first,
};

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  test('every drawing that has shipped has a dish here', () {
    // Otherwise the picture below quietly stops covering the set.
    expect(_dishes.keys.toSet(), kArtworkShipped);
  });

  test('and each of those dishes finds its own drawing', () {
    for (final MapEntry<String, String> dish in _dishes.entries) {
      expect(
        pickRecipeArtwork(title: dish.value),
        dish.key,
        reason: '"${dish.value}" no longer finds ${dish.key}',
      );
    }
  });

  for (final Scene scene in <Scene>[
    const Scene(name: 'recipe-artwork'),
    const Scene(name: 'recipe-artwork-dark', brightness: Brightness.dark),
    const Scene(name: 'recipe-artwork-desktop', size: Size(1280, 900)),
  ]) {
    testWidgets('${scene.name}: a library of drawn dishes', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        recipes: <Recipe>[
          for (final MapEntry<String, String> dish in _dishes.entries)
            aRecipe(id: dish.key, title: dish.value, servings: 4),
        ],
      );
      await tester.tap(find.text('Recipes').last);
      await pumpFrames(tester, frames: 12);

      // Scrolled, so the count is of what the list built rather than of
      // what it holds: a hundred and fifty rows do not fit on a phone.
      expect(
        find.byType(RecipeArt),
        findsWidgets,
        reason: 'no dish is wearing its drawing',
      );

      // Decoded by hand before the picture is taken. A widget test paints
      // an asset image as nothing at all until its bytes have been read,
      // and reading them is asynchronous — so the first run of this wrote
      // six rows with six blank squares and still passed every assertion
      // above. The drawings are reachable; they were simply not there yet.
      await tester.runAsync(() async {
        for (final RecipeArt art in tester.widgetList<RecipeArt>(
          find.byType(RecipeArt),
        )) {
          await precacheImage(
            AssetImage(RecipeArt.assetFor(art.artworkId!)),
            tester.element(find.byType(RecipeArt).first),
          );
        }
      });
      await pumpFrames(tester, frames: 4);

      await writeScene(tester, scene);
    });
  }
}
