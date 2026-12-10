@Tags(<String>['render'])
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/domain/models/package_nutrition.dart';
import 'package:hearth/features/foods/food_draft.dart';
import 'package:hearth/features/foods/multipack_screen.dart';

import '../support/app_harness.dart';
import 'gallery.dart';

/// A box of six pots (S35).
///
/// Worth a picture rather than a finder, for the reason the screen exists:
/// the whole argument is that one pot and one whole pack read as two
/// different portions with two different figures, which is a fact about how
/// it looks and not about what it holds.
const List<Scene> _scenes = <Scene>[
  Scene(name: 'multipack-phone'),
  Scene(name: 'multipack-dark', brightness: Brightness.dark),
  Scene(name: 'multipack-small-3x', size: Size(320, 568), textScale: 3),
];

/// The half-filled state: a container entered, the pack count not yet.
const List<Scene> _empty = <Scene>[Scene(name: 'multipack-unfilled')];

FoodDraft _draft({String count = '6'}) => FoodDraft(
  name: 'Greek yoghurt',
  packSize: count.isEmpty ? '' : '$count pieces',
  servingsPerPackage: count,
  packageServingId: 'pot',
  packageEquivalence: PackageEquivalence.multipack,
  servings: const <ServingDraft>[
    ServingDraft(
      id: 'pot',
      amount: '170',
      unitId: 'g',
      kcal: '100',
      protein: '17',
      carbs: '6',
      fat: '0',
    ),
  ],
);

void main() {
  setUpAll(() async {
    if (renderingGallery) await loadIconFont();
  });

  Future<void> show(WidgetTester tester, Scene scene, FoodDraft draft) async {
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
        MaterialPageRoute<FoodDraft>(
          builder: (BuildContext _) => MultipackScreen(draft: draft),
        ),
      ),
    );
    await pumpFrames(tester, frames: 14);
  }

  for (final Scene scene in _scenes) {
    testWidgets('${scene.name}: one pot and one whole pack', (
      WidgetTester tester,
    ) async {
      await show(tester, scene, _draft());

      expect(find.text('One inner container'), findsOneWidget);
      expect(find.text('One outer package'), findsOneWidget);
      expect(find.text('1 pack = 6 × 170 g'), findsOneWidget);
      // Two figures, each with its own basis — never one that could be read
      // as either.
      expect(find.text('per 170 g'), findsOneWidget);
      expect(find.textContaining('per whole pack'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }

  for (final Scene scene in _empty) {
    testWidgets('${scene.name}: nothing claimed before it is known', (
      WidgetTester tester,
    ) async {
      await show(tester, scene, _draft(count: ''));

      expect(find.byKey(const Key('multipack-preview')), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Use these portions'),
        findsOneWidget,
      );
      expect(find.textContaining('to use them'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await writeScene(tester, scene);
    });
  }
}
