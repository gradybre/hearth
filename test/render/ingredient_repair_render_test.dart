@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/data/auth/local_auth_gateway.dart';

import '../features/foods/label_scan_test.dart' show FakeLabelReader;
import '../support/app_harness.dart';
import '../support/fixtures.dart';
import '../support/swept_surfaces.dart';
import 'gallery.dart';

const _scenes = <Scene>[
  Scene(name: 'ingredient-repair-phone'),
  Scene(name: 'ingredient-repair-dark', brightness: Brightness.dark),
  Scene(name: 'ingredient-repair-desktop', size: Size(1280, 900)),
  Scene(name: 'ingredient-repair-small-3x', size: Size(320, 568), textScale: 3),
  Scene(
    name: 'ingredient-repair-small-dark-3x',
    size: Size(320, 568),
    textScale: 3,
    brightness: Brightness.dark,
  ),
];

Future<void> _tap(WidgetTester tester, Finder target) async {
  // Scrolled to, not merely ensured visible. S14 moved the recipe editor's
  // essentials to the top and folded the rest, so on a 320pt window the
  // ingredient line this repairs is below the fold and a lazy list has not
  // built it -- which `ensureVisible` reports as a widget that is not there.
  await SweepTools(tester).reach(target);
}

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });
  for (final scene in _scenes) {
    testWidgets('${scene.name}: every ingredient repair choice is reachable', (
      tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        viewPadding: const EdgeInsets.only(top: 24, bottom: 34),
        labelReader: FakeLabelReader(),
        foods: [
          aFoodPer100g(
            'White onion',
            id: 'onion',
            kcal: 40,
          ).withHousehold(LocalAuthGateway.account.householdId),
        ],
      );
      await addRecipeVia(tester, 'Write or paste a recipe');
      final ingredients = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            (widget.decoration?.hintText ?? '').startsWith('2 tbsp olive oil'),
      );
      await tester.enterText(ingredients, '2 tbsp white onion, finely chopped');
      await pumpFrames(tester, frames: 20);
      await _tap(tester, find.text('white onion, finely chopped'));
      await _tap(tester, find.text('White onion'));
      await _tap(tester, find.text('white onion, finely chopped'));
      // Model an OS text-size change while this real production sheet is open.
      tester.platformDispatcher.textScaleFactorTestValue = scene.textScale;
      await pumpFrames(tester, frames: 12);
      expect(tester.takeException(), isNull);
      await writeScene(tester, Scene(name: '${scene.name}-start'));
      final choices = <String>[
        'Add a serving in tbsp',
        "Read the packet's label",
        'Match a different food',
        'Scan the packet instead',
        // N20 split one unmatch into two actions: removing the line's
        // match, and forgetting the household rule it taught. This sheet
        // offers the first.
        'Remove from this recipe',
        "Nothing to match — it's a seasoning",
      ];
      for (var index = 0; index < choices.length; index++) {
        final choice = find.text(choices[index]);
        await tester.ensureVisible(choice);
        await pumpFrames(tester, frames: 4);
        expect(choice.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await writeScene(tester, Scene(name: '${scene.name}-choice-$index'));
      }
    }, skip: !renderingGallery);
  }
}
