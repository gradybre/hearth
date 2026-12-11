@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/auth/local_auth_gateway.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';
import '../support/swept_surfaces.dart';
import 'gallery.dart';

/// The screens phases 1 to 3 changed that had no picture of their own.
///
/// The flagships were rendered as each phase landed; these are the rest of
/// the redesign's surfaces, drawn once at the end so the implemented set can
/// be held against the mockups screen for screen. Each one is a finding:
/// a food that could not be created without leaving the meal (S01-S03), Save
/// that used to do nothing visible (F01), a recipe editor that opened on
/// three screens of decoration (F14), a food detail that led with a label
/// serving nobody eats (S23), and a menu item that could not be logged
/// without inventing a recipe for it (F15).
void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  // Household-owned, because the library shows the household's foods and a
  // fixture without one is in the database and on no screen.
  Food oats() => aFood(
    'Rolled oats',
    id: 'f-oats',
    brand: 'Everyday Pantry',
    servingOptions: <ServingOption>[
      aServing(
        amount: 40,
        unit: Units.gram,
        macros: const Macros(kcal: 150, proteinG: 5, carbG: 27, fatG: 3),
      ),
      aServing(
        amount: 100,
        unit: Units.gram,
        macros: const Macros(kcal: 375, proteinG: 13, carbG: 68, fatG: 7),
      ),
    ],
  ).withHousehold(LocalAuthGateway.account.householdId);

  Food nuggets() => aFood(
    'Nuggets',
    id: 'f-freddys-nuggets',
    brand: 'Freddys',
    source: FoodSource.restaurant,
    menuGroup: 'Mains',
    menuOrder: 0,
    servingOptions: <ServingOption>[
      aServing(
        amount: 5,
        unit: Units.piece,
        macros: const Macros(kcal: 250, proteinG: 13, carbG: 11, fatG: 17),
      ),
    ],
  );

  Future<void> openApp(WidgetTester tester, Scene scene) async {
    await pumpHearthApp(
      tester,
      size: scene.size,
      brightness: scene.brightness,
      textScale: scene.textScale,
      viewPadding: const EdgeInsets.only(top: 24, bottom: 34),
      foods: <Food>[oats(), nuggets()],
      recipes: <Recipe>[
        aRecipe(id: 'r-chili', title: 'Black bean chili', servings: 4),
      ],
    );
    await pumpFrames(tester, frames: 12);
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's08-food-save-validation', size: Size(390, 900)),
    Scene(
      name: 's08-food-save-validation-dark',
      size: Size(390, 900),
      brightness: Brightness.dark,
    ),
  ]) {
    testWidgets('${scene.name}: Save says what it is waiting for', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      final SweepTools tools = SweepTools(tester);
      await tools.tab('Foods');
      await tools.reach(find.text('Add food'));
      await tools.reach(find.text('Enter it by hand'));
      // Save with nothing in it, which used to flip a flag and otherwise
      // leave the screen exactly as it was (F01).
      await tools.reach(find.widgetWithText(FilledButton, 'Save'));

      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    }, skip: !renderingGallery);
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's23-food-portion-first-detail'),
    Scene(
      name: 's23-food-portion-first-detail-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: the portion leads, the label follows', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      final SweepTools tools = SweepTools(tester);
      await tools.tab('Foods');
      // The library writes the name and the brand into one line, so the
      // food's own name is a substring rather than a Text of its own.
      await tools.reach(find.textContaining('Rolled oats'));

      // On a 320pt phone at three times the text the action at the foot is
      // several screens down; what this scene is of is the top.
      expect(find.textContaining('Rolled oats'), findsWidgets);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    }, skip: !renderingGallery);
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's03-add-food-from-a-meal', size: Size(390, 900)),
    Scene(
      name: 's03-add-food-from-a-meal-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: three ways in, without leaving the meal', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      final SweepTools tools = SweepTools(tester);
      await tools.tab('Diary');
      await tools.reach(find.byTooltip('Add to breakfast'));
      await tools.reach(find.byKey(const Key('log-add-new-food')));

      expect(find.text('Enter it by hand'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    }, skip: !renderingGallery);
  }

  for (final Scene scene in const <Scene>[
    Scene(name: 's14-recipe-focused-editor', size: Size(390, 900)),
    Scene(
      name: 's14-recipe-focused-editor-small-3x',
      size: Size(320, 568),
      textScale: 3,
    ),
  ]) {
    testWidgets('${scene.name}: essentials lead, the rest folds', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      await addRecipeVia(tester, 'Write or paste a recipe');
      await pumpFrames(tester, frames: 12);

      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    }, skip: !renderingGallery);
  }

  for (final Scene scene in const <Scene>[
    // Tall enough to hold the whole sheet: the line this scene is of is the
    // last thing on it, and a picture of the half above it says nothing.
    Scene(name: 's29-restaurant-item-portion', size: Size(390, 1200)),
    Scene(
      name: 's29-restaurant-item-portion-dark',
      size: Size(390, 1200),
      brightness: Brightness.dark,
    ),
  ]) {
    testWidgets('${scene.name}: a menu item, logged as itself', (
      WidgetTester tester,
    ) async {
      await openApp(tester, scene);
      final SweepTools tools = SweepTools(tester);
      // From the meal rather than from the library, which is the path this
      // screen exists for: entered that way the sheet already knows the day
      // and the slot, and does not stop to ask for them.
      await tools.tab('Diary');
      await tools.reach(find.byTooltip('Add to dinner'));
      await tools.reach(find.text('Restaurant meal'));
      await tools.reach(find.text('Freddys'));
      // Tapping the row selects it and names the two routes off it; the
      // review action is what opens the portion sheet (S29).
      await tools.reach(find.text('Nuggets'));
      await tools.reach(find.text('Review selected item'));

      expect(
        find.text('Logs the menu item directly. No recipe will be created.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    }, skip: !renderingGallery);
  }
}
