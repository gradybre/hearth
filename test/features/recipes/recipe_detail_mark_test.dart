import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/widgets/recipe_art.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/recipes/recipe_artwork.dart';
import 'package:hearth/features/recipes/recipe_icon.dart';

import '../../support/app_harness.dart';
import '../../support/fixtures.dart';

/// The mark beside a recipe's title, and which of the two drawings it is.
///
/// A recipe can carry two pictures of itself and they age differently. The
/// house's artwork is *picked from the title* on every build, so it follows a
/// rename. The recipe's own sketch is drawn once, usually by the model at
/// creation, and *stored*, so it does not follow anything.
///
/// The library row has always preferred the artwork and fallen through to the
/// sketch. The detail screen drew the sketch alone, which is how a salad that
/// stopped having chicken in it went on showing a piece of chicken on the one
/// screen you open to check — while the library, two taps away, had already
/// moved on. Same recipe, two answers, and the stale one on the screen that
/// looks authoritative.
const String chickenSketch =
    '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor">'
    '<path d="M6 12h12l-1 8H7z"/><path d="M8 12a4 4 0 018 0"/>'
    '</svg>';

Recipe salad({String title = 'Chicken salad', String? iconSvg}) => aRecipe(
  id: 'r-salad',
  title: title,
  servings: 2,
  ingredients: <RecipeIngredient>[anIngredient('romaine')],
  steps: <RecipeStep>[aStep('Toss it.')],
  iconSvg: iconSvg,
);

Future<void> openRecipe(WidgetTester tester, Recipe recipe) async {
  await pumpHearthApp(
    tester,
    startTab: 'Recipes',
    recipes: <Recipe>[recipe],
    size: const Size(390, 844),
  );
  await pumpFrames(tester);
  await tester.tap(find.text(recipe.title).first);
  await pumpFrames(tester, frames: 20);
}

void main() {
  group('which drawing a title carries', () {
    test('a chicken salad is a salad', () {
      // The premise the screen test rests on, and it was already right.
      expect(pickRecipeArtwork(title: 'Chicken salad'), 'salad-bowl');
    });

    test('and saying it has no chicken in it does not make it chicken', () {
      // The reported bug, in one line. Renaming did not fail to update the
      // drawing — it updated it to something worse, because "w/o" came apart
      // into two bare letters and left the title mentioning chicken twice,
      // the second time furthest along, which is the tie-break.
      expect(
        pickRecipeArtwork(title: 'Chicken salad w/o chicken'),
        'salad-bowl',
      );
      expect(
        pickRecipeArtwork(title: 'Chicken salad without chicken'),
        'salad-bowl',
      );
    });

    test('the library this was reported from, title for title', () {
      // The real titles, not a paraphrase of them. The first is the one that
      // was drawn as a pair of drumsticks: "Chicken" appears *only* in the
      // negated tail, so every word describing what the dish actually is sits
      // in front of the "w/o" and lost to the one word saying what is not in
      // it.
      expect(
        pickRecipeArtwork(title: 'Cheddar & Raisin Lunch Salad w/o Chicken'),
        'salad-bowl',
      );
      // And the three sharing the screen with it do not move. A ranking
      // change is only safe if it is this narrow.
      expect(
        pickRecipeArtwork(title: 'Chicken, Cheddar & Raisin Lunch Salad'),
        'salad-bowl',
      );
      expect(
        pickRecipeArtwork(title: 'Big-Batch Beef and Sweet Potato Hash'),
        'sweet-potato',
      );
      expect(pickRecipeArtwork(title: 'Turkey Pepper Soup'), 'soup-bowl');
    });

    test('a negation that is only part of a dish name is left alone', () {
      // The opposite direction, and the reason the marker list is two words
      // and not every word that reads like a negation. Cutting at "no" or
      // "free" would hand each of these to the word in front of it.
      expect(pickRecipeArtwork(title: 'No-bake brownies'), 'brownie');
      expect(
        pickRecipeArtwork(title: 'Sugar free flapjacks'),
        isNot('sugar-bag'),
      );
    });

    test('and a title nothing fits is left with no artwork at all', () {
      expect(pickRecipeArtwork(title: 'Zzzzyx'), isNull);
    });
  });

  group('the mark beside the title', () {
    testWidgets('is the artwork, not the sketch drawn before the rename', (
      WidgetTester tester,
    ) async {
      await openRecipe(tester, salad(iconSvg: chickenSketch));

      // Both exist for this recipe. Only the one that can still be right is
      // on screen.
      expect(find.byType(RecipeArt), findsOneWidget);
      expect(find.byType(RecipeIcon), findsNothing);
    });

    testWidgets('falls through to the sketch when no artwork fits', (
      WidgetTester tester,
    ) async {
      // The opposite direction, and the reason this is a fall-through rather
      // than a replacement: a recipe the registry has no drawing for still
      // has its own, and dropping it would trade one stale picture for none.
      await openRecipe(tester, salad(title: 'Zzzzyx', iconSvg: chickenSketch));

      expect(find.byType(RecipeIcon), findsOneWidget);
    });

    testWidgets('and draws nothing when the recipe has neither', (
      WidgetTester tester,
    ) async {
      await openRecipe(tester, salad(title: 'Zzzzyx'));

      expect(find.byType(RecipeArt), findsNothing);
      expect(find.byType(RecipeIcon), findsNothing);
    });
  });
}
