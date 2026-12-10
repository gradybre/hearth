@Tags(<String>['render'])
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/units/quantity.dart';
import 'package:hearth/domain/units/unit.dart';
import 'package:hearth/features/foods/food_draft.dart';
import 'package:hearth/features/foods/package_review_screen.dart';

import '../support/app_harness.dart';
import '../support/fixtures.dart';
import 'gallery.dart';

/// The question Save asks about an unreviewed package (S34).
///
/// Worth a picture rather than a finder: the whole argument for this screen
/// is that the figure for the whole package is a claim somebody can check at
/// a glance, which is a thing about how it reads, not about what it holds.
const List<Scene> _devices = <Scene>[
  Scene(name: 'package-review-phone'),
  Scene(name: 'package-review-dark', brightness: Brightness.dark),
  Scene(name: 'package-review-small-3x', size: Size(320, 568), textScale: 3),
];

/// The same screen when the two amounts describe different food (S09).
const List<Scene> _conflict = <Scene>[Scene(name: 'package-conflict-phone')];

FoodDraft _draft() {
  final Food beans = aFood(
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
    ],
  );
  return FoodDraft.fromFood(beans).copyWith(
    servingsPerPackage: '3.5',
    packageServingId: 'serving-cup',
    packageServingsApproximate: true,
  );
}

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  for (final Scene scene in _devices) {
    testWidgets('${scene.name}: the question Save asks', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        textScale: scene.textScale,
      );
      // Pushed onto the running app rather than pumped bare, so it is drawn
      // under the real theme and the real text scaling.
      final BuildContext context = tester.element(find.byType(Scaffold).first);
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<PackageReviewChoice>(
            builder: (BuildContext _) => PackageReviewScreen(draft: _draft()),
          ),
        ),
      );
      await pumpFrames(tester, frames: 14);

      expect(find.text('One package'), findsOneWidget);
      // Exactly one of each, at every scale: the actions move into the
      // scroll view past the reflow threshold rather than being drawn twice.
      expect(find.text('Confirm & save food'), findsOneWidget);
      expect(find.text('Save without this conversion'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in _conflict) {
    testWidgets('${scene.name}: two amounts that disagree', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        textScale: scene.textScale,
      );
      final BuildContext context = tester.element(find.byType(Scaffold).first);
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<PackageReviewChoice>(
            builder: (BuildContext _) => PackageReviewScreen(
              draft: _draft().copyWith(
                packageReviewNotes: const <String>[
                  'The label serving is drained; this needs manual '
                      'confirmation.',
                ],
              ),
            ),
          ),
        ),
      );
      await pumpFrames(tester, frames: 14);

      // No Confirm: confirming would write a figure wrong by however much
      // liquid was in the can.
      expect(find.text('Confirm & save food'), findsNothing);
      expect(find.text('Save without package conversion'), findsOneWidget);
      expect(find.text('Correct the package or serving'), findsOneWidget);
      // Nor the figure computed through the relationship being disputed: it
      // is wrong by however much liquid was in the can, and printing it here
      // would invite somebody to believe it anyway.
      expect(find.textContaining('385'), findsNothing);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }
}
