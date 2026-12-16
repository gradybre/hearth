@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/recipes/published_measure_lookup_flow_test.dart'
    show openFixSheetForRender;
import 'gallery.dart';

/// The sheet a flagged line opens, photographed as a cook would meet it.
///
/// Worth a picture rather than only assertions: the complaint it answers was
/// not that an option was missing but that six of them looked alike, and
/// whether they still do is a question about the page, not the widget tree.
const List<Scene> _scenes = <Scene>[
  Scene(name: 'fix-sheet-phone'),
  Scene(name: 'fix-sheet-dark', brightness: Brightness.dark),
];

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  for (final Scene scene in _scenes) {
    testWidgets('${scene.name}: what to do about an unweighable line', (
      WidgetTester tester,
    ) async {
      await openFixSheetForRender(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        textScale: scene.textScale,
      );

      if (renderingGallery) await writeScene(tester, scene);
    });
  }
}
