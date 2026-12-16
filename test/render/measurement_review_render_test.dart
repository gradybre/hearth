@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/domain/measurement/measurement_review.dart';
import 'package:hearth/features/recipes/measurement_review_screen.dart';

import '../support/app_harness.dart';
import '../support/salad.dart';
import 'gallery.dart';

/// The sizes the packet asks to see a change at: a phone, dark, a desktop
/// width, and the small-and-enlarged corner where layouts break.
const List<Scene> _scenes = <Scene>[
  Scene(name: 'measurement-review-phone'),
  Scene(name: 'measurement-review-dark', brightness: Brightness.dark),
  Scene(name: 'measurement-review-desktop', size: Size(1280, 900)),
  Scene(
    name: 'measurement-review-small-3x',
    size: Size(320, 568),
    textScale: 3,
  ),
];

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  for (final Scene scene in _scenes) {
    testWidgets('${scene.name}: the consolidated measurement review', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = scene.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: scene.brightness == Brightness.dark
              ? HearthTheme.dark()
              : HearthTheme.light(),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scene.textScale)),
            child: child!,
          ),
          home: MeasurementReviewScreen(
            review: MeasurementReview.forRecipe(
              recipe: salad(),
              foods: saladFoods(),
            ),
            recipeTitle: 'salad',
            onChoose: (MeasurementReviewRow row) {},
            onSkip: () {},
          ),
        ),
      );
      await pumpFrames(tester, frames: 6);

      expect(tester.takeException(), isNull);
      if (renderingGallery) await writeScene(tester, scene);
    });
  }
}
