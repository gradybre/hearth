@Tags(<String>['render'])
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';

import '../features/foods/editor_navigation.dart';
import '../support/app_harness.dart';
import '../support/fixtures.dart';
import 'gallery.dart';

/// The focused food editor and the screen it hands the setup to (S06, S07).
///
/// Pictures of the two halves of the split, so the layout can be judged
/// rather than inferred from a finder: what the editor leads with, what the
/// fold is holding, and what moved a tap away.
const List<Scene> _devices = <Scene>[
  Scene(name: 'food-editor-focus-phone'),
  Scene(name: 'food-editor-focus-dark', brightness: Brightness.dark),
  Scene(name: 'food-editor-focus-small-3x', size: Size(320, 568), textScale: 3),
];

Food _blackBeans() => aFood(
  'Black beans, low sodium',
  id: 'food-beans',
  brand: 'Everyday Pantry',
  packSize: Quantity.of(14.5, Units.ounce),
  servingOptions: <ServingOption>[
    aServing(
      id: 'serving-cup',
      amount: 0.5,
      unit: Units.cup,
      macros: const Macros(kcal: 110, proteinG: 7, carbG: 20, fatG: 0.5),
    ),
    aServing(
      id: 'serving-g',
      amount: 117,
      unit: Units.gram,
      macros: const Macros(kcal: 110, proteinG: 7, carbG: 20, fatG: 0.5),
    ),
  ],
);

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  for (final Scene scene in _devices) {
    testWidgets('${scene.name}: the editor leads with the label', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        textScale: scene.textScale,
        foods: <Food>[_blackBeans()],
      );
      // Straight to the route rather than through the tab bar: at three
      // times the text on a 320-point phone the bar's labels are gone, and
      // this test is about the editor rather than about reaching it.
      final BuildContext context = tester.element(find.byType(Scaffold).first);
      unawaited(GoRouter.of(context).push('/food/food-beans'));
      await pumpFrames(tester, frames: 14);

      // The task, not the setup: the name, the brand, and the serving every
      // figure below describes.
      expect(find.text('Nutrition on the label'), findsOneWidget);
      expect(find.textContaining('For 1 serving'), findsOneWidget);
      expect(find.text('Package & other portions'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);

      await openServingAndPackage(tester);
      expect(find.text('Serving & package'), findsOneWidget);
      expect(find.text('Package & nutrition'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, Scene(name: '${scene.name}-portions'));
    });
  }
}
