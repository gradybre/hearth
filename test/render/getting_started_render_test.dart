@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/shell/launch_target.dart';

import '../support/app_harness.dart';
import '../support/swept_surfaces.dart';
import 'gallery.dart';

/// The getting-started card (review N19).
///
/// The gallery's own `today-first-use` scenes photograph the screen it
/// lives on, and the card is deliberately below the fold there — N09's
/// promise about what the day shows without scrolling is not spent on a
/// card about how to use it. So this one scrolls to the card and takes its
/// picture, which the gallery's single unscrolled frame cannot.
const List<Scene> _scenes = <Scene>[
  Scene(name: 'getting-started-phone', target: LaunchTarget.today),
  Scene(
    name: 'getting-started-phone-dark',
    target: LaunchTarget.today,
    brightness: Brightness.dark,
  ),
  Scene(
    name: 'getting-started-small-3x',
    target: LaunchTarget.today,
    size: Size(320, 568),
    textScale: 3,
  ),
];

void main() {
  // In setUpAll, like every other render file: loading a font inside a
  // widget test's fake async never completes.
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  for (final Scene scene in _scenes) {
    testWidgets('getting started: ${scene.name}', (WidgetTester tester) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        textScale: scene.textScale,
        brightness: scene.brightness,
        viewPadding: const EdgeInsets.only(top: 47, bottom: 34),
        launchTarget: scene.target,
      );
      await pumpFrames(tester, frames: 20);

      await SweepTools(tester).bring(find.text('Getting started'));
      await pumpFrames(tester, frames: 6);

      // A weak assertion before the capture: a screen that failed to build
      // would still write a perfectly valid picture of nothing.
      expect(find.text('Getting started'), findsOneWidget);
      expect(find.text('Connect your household'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    }, skip: !renderingGallery);
  }
}
