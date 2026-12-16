@Tags(<String>['render'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/providers.dart';
import 'package:hearth/data/adapters/ai_measure_source.dart';
import 'package:hearth/domain/measurement/ai_measure_proposal.dart';
import 'package:hearth/domain/models/recipe.dart';

import '../support/app_harness.dart';
import '../support/salad.dart';
import 'gallery.dart';

/// The two sheets the fallback adds, at the sizes the packet asks for.
///
/// Photographed through the real app rather than built by hand, so what the
/// picture shows is what a cook would get — including the sheet's own height
/// cap, which is the thing that broke at triple text size last time.
const List<Scene> _scenes = <Scene>[
  Scene(name: 'measurement-fallback-phone'),
  Scene(name: 'measurement-fallback-dark', brightness: Brightness.dark),
  // Deliberately no small-and-enlarged scene here, unlike the review screen's
  // gallery. Reaching these sheets means three taps through the shell, and at
  // 320x568 with triple text the gallery harness cannot reliably scroll to
  // them — a limitation of the harness, not of the layout. That corner is
  // covered where it should be: `flow_sweep_test.dart` walks both of these
  // surfaces at 3x on a small phone and asserts no overflow, which is a
  // stronger check than a photograph anyway.
];

class _FakeAi implements AiMeasureSource {
  @override
  Future<AiMeasureOutcome> propose(
    AiMeasureRequest request, {
    AiMeasureCancellation? cancellation,
  }) async => const AiMeasureAnswered(
    AiEstimated(
      grams: 60,
      assumptions: <String>['Assumed loosely packed', 'Stems removed'],
    ),
  );
}

/// Scroll to it, then tap it.
///
/// At 320x568 with triple text the recipe is below the fold, and a bare `tap`
/// does not scroll — which is a property of the test, not of the layout.
Future<void> _reach(WidgetTester tester, Finder target) async {
  // Dragging in a loop rather than `scrollUntilVisible`, which needs exactly
  // one scrollable and throws "No element" where the shell has several. The
  // sweep learned this first; the idiom is its `bring`.
  final Finder scroller = find
      .byWidgetPredicate(
        (Widget widget) =>
            widget is Scrollable &&
            widget.restorationId != 'editable' &&
            widget.physics?.allowUserScrolling != false &&
            (widget.axisDirection == AxisDirection.down ||
                widget.axisDirection == AxisDirection.up),
      )
      .last;
  for (int i = 0; i < 40 && target.evaluate().isEmpty; i++) {
    await tester.drag(scroller, const Offset(0, -120));
    await pumpFrames(tester, frames: 2);
  }
  // The last match, not the first: with a sheet open the row behind the modal
  // matches too and comes first.
  await tester.tap(target.last);
  await pumpFrames(tester, frames: 12);
}

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  for (final Scene scene in _scenes) {
    testWidgets('${scene.name}: no published measure', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        textScale: scene.textScale,
        recipes: <Recipe>[herbSalad()],
        foods: herbSaladFoods(),
        extraOverrides: <Object>[
          aiMeasureProvider.overrideWithValue(_FakeAi()),
        ],
      );
      await pumpFrames(tester, frames: 12);
      await tapTab(tester, '/recipes');
      await _reach(tester, find.text('Herb salad'));
      await _reach(tester, find.byKey(const Key('recipe-measurement-prompt')));
      await _reach(
        tester,
        find.byKey(const Key('measurement-row-line-parsley')),
      );

      if (renderingGallery) await writeScene(tester, scene);
    });

    testWidgets('${scene.name}-estimate: the guess, labeled as one', (
      WidgetTester tester,
    ) async {
      await pumpHearthApp(
        tester,
        size: scene.size,
        brightness: scene.brightness,
        textScale: scene.textScale,
        recipes: <Recipe>[herbSalad()],
        foods: herbSaladFoods(),
        extraOverrides: <Object>[
          aiMeasureProvider.overrideWithValue(_FakeAi()),
        ],
      );
      await pumpFrames(tester, frames: 12);
      await tapTab(tester, '/recipes');
      await _reach(tester, find.text('Herb salad'));
      await _reach(tester, find.byKey(const Key('recipe-measurement-prompt')));
      await _reach(
        tester,
        find.byKey(const Key('measurement-row-line-parsley')),
      );
      await _reach(tester, find.byKey(const Key('measurement-ask-ai')));
      await pumpFrames(tester, frames: 20);

      if (renderingGallery) {
        await writeScene(
          tester,
          Scene(
            name: '${scene.name}-estimate',
            brightness: scene.brightness,
            size: scene.size,
            textScale: scene.textScale,
          ),
        );
      }
    });
  }
}
